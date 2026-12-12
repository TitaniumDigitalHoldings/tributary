/* SPDX-License-Identifier: Apache-2.0 */
#include "publisher.h"

#include "must.h"

#include <ucdr/microcdr.h>
#include <uxr/client/client.h>
#include <uxr/client/util/ping.h>

#include <errno.h>
#include <sched.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#define STREAM_HISTORY 8
#define STREAM_BUFFER_SIZE (UXR_CONFIG_UDP_TRANSPORT_MTU * STREAM_HISTORY)

/* How long to wait for the Agent before calling a step failed. */
#define CREATE_TIMEOUT_MS 1000
#define DELIVERY_TIMEOUT_MS 500
#define PING_TIMEOUT_MS 200
#define RETRY_DELAY_MS 500
#define IDLE_WAIT_MS 250
/* With nothing to publish, ping the Agent every this many idle waits. */
#define PING_EVERY_IDLE 4
/* After creating data writers, wait this long before publishing on them, so
 * DDS discovery can match the readers first. With the ROS 2 default
 * (volatile) QoS a reader misses anything sent before it matched: messages
 * queued while the Agent was down reached the restarted Agent but not the
 * reader (DECISIONS.md D10). Taken once when a session opens (for every topic
 * written before, together) and once when a new topic gets its writer. Nothing
 * leaves the queue meanwhile; writers do not wait for it. */
#define DISCOVERY_GRACE_MS 1000

#define ROS2_STRING_TYPE "std_msgs::msg::dds_::String_"

struct link {
    uxrUDPTransport transport;
    bool transport_open;
    uxrSession session;
    uxrStreamId out;
    uxrStreamId in;
    bool created[ROS2FS_TOPICS_MAX]; /* entities exist in this session */
    bool used[ROS2FS_TOPICS_MAX];    /* entities were created in some session */
    uint8_t out_buffer[STREAM_BUFFER_SIZE];
    uint8_t in_buffer[STREAM_BUFFER_SIZE];
};

static void sleep_ms(unsigned ms)
{
    struct timespec ts = {(time_t)(ms / 1000U), (long)(ms % 1000U) * 1000000L};

    /* nanosleep fails only with EINTR (sleep the rest) or EINVAL, which
     * these values cannot cause. */
    while (nanosleep(&ts, &ts) != 0 && errno == EINTR) {
    }
}

static void note(const char *what)
{
    (void)fprintf(stderr, "ros2fs: %s\n", what);
}

static bool open_session(struct ros2fs_publisher *p, struct link *l)
{
    uxrObjectId participant = uxr_object_id(0x01, UXR_PARTICIPANT_ID);
    uint16_t request;
    uint8_t status;

    uxr_init_session(&l->session, &l->transport.comm, p->config.session_key);
    /* One attempt per call: the loop retries, and a stop request is seen
     * between attempts instead of after the Client's ten. */
    if (!uxr_create_session_retries(&l->session, 1)) {
        return false;
    }
    l->out = uxr_create_output_reliable_stream(&l->session, l->out_buffer, sizeof(l->out_buffer),
                                               STREAM_HISTORY);
    l->in = uxr_create_input_reliable_stream(&l->session, l->in_buffer, sizeof(l->in_buffer),
                                             STREAM_HISTORY);
    request = uxr_buffer_create_participant_bin(&l->session, l->out, participant,
                                                p->config.domain_id, "ros2fs", UXR_REPLACE);
    if (!uxr_run_session_until_all_status(&l->session, CREATE_TIMEOUT_MS, &request, &status, 1)) {
        if (!uxr_delete_session_retries(&l->session, 1)) {
            note("the Agent did not confirm closing the half-open session");
        }
        return false;
    }
    memset(l->created, 0, sizeof(l->created));
    return true;
}

static bool create_topic(struct ros2fs_publisher *p, struct link *l, unsigned index)
{
    char name[ROS2FS_TOPIC_MAX + 1];
    char dds_name[ROS2FS_TOPIC_MAX + 4];
    uint16_t id = (uint16_t)(index + 1U);
    uxrObjectId participant = uxr_object_id(0x01, UXR_PARTICIPANT_ID);
    uxrObjectId topic = uxr_object_id(id, UXR_TOPIC_ID);
    uxrObjectId publisher = uxr_object_id(id, UXR_PUBLISHER_ID);
    uxrObjectId writer = uxr_object_id(id, UXR_DATAWRITER_ID);
    /* The ROS 2 default profile: reliable, volatile, keep the last 10. */
    uxrQoS_t qos = {.durability = UXR_DURABILITY_VOLATILE,
                    .reliability = UXR_RELIABILITY_RELIABLE,
                    .history = UXR_HISTORY_KEEP_LAST,
                    .depth = 10};
    uint16_t requests[3];
    uint8_t status[3];

    if (!ros2fs_topics_name(p->topics, index, name, sizeof(name)) ||
        !ros2fs_dds_topic_name(name, dds_name, sizeof(dds_name))) {
        return false;
    }
    requests[0] = uxr_buffer_create_topic_bin(&l->session, l->out, topic, participant, dds_name,
                                              ROS2_STRING_TYPE, UXR_REPLACE);
    requests[1] =
        uxr_buffer_create_publisher_bin(&l->session, l->out, publisher, participant, UXR_REPLACE);
    requests[2] = uxr_buffer_create_datawriter_bin(&l->session, l->out, writer, publisher, topic,
                                                   qos, UXR_REPLACE);
    return uxr_run_session_until_all_status(&l->session, CREATE_TIMEOUT_MS, requests, status, 3);
}

/* Right after a session opens, creates the entities of every topic used in
 * an earlier session, so one discovery grace covers them all (D10). A topic
 * that fails here is left for its next message, which retries it. Returns
 * how many it created. */
static unsigned recreate_topics(struct ros2fs_publisher *p, struct link *l)
{
    unsigned created = 0;
    unsigned i;

    for (i = 0; i < ROS2FS_TOPICS_MAX && !atomic_load(&p->stop); ++i) {
        if (!l->used[i]) {
            continue;
        }
        l->created[i] = create_topic(p, l, i);
        if (l->created[i]) {
            ++created;
        } else {
            note("could not re-create a topic; it is retried on its next message");
        }
    }
    return created;
}

static bool publish(struct link *l, const struct ros2fs_msg *m)
{
    /* A CDR string carries its terminating NUL, so copy into a C string. */
    char text[ROS2FS_MSG_MAX + 1];
    uxrObjectId writer = uxr_object_id((uint16_t)(m->topic + 1U), UXR_DATAWRITER_ID);
    uint32_t size;
    ucdrBuffer ub;

    memcpy(text, m->data, m->len);
    text[m->len] = '\0';
    /* The CDR string: a 4-byte length, the bytes and the NUL. */
    size = 4U + (uint32_t)m->len + 1U;
    if (uxr_prepare_output_stream(&l->session, l->out, writer, &ub, size) ==
        UXR_INVALID_REQUEST_ID) {
        return false;
    }
    if (!ucdr_serialize_string(&ub, text)) {
        return false;
    }
    return uxr_run_session_until_confirm_delivery(&l->session, DELIVERY_TIMEOUT_MS);
}

static void drop_session(struct ros2fs_publisher *p, const char *why)
{
    atomic_store(&p->stats->connected, false);
    note(why);
}

/* The publisher thread's link to the Agent; one per process. */
static struct link l;

static void close_transport(void)
{
    if (l.transport_open) {
        if (!uxr_close_udp_transport(&l.transport)) {
            note("could not close the UDP transport");
        }
        l.transport_open = false;
    }
}

static void *publisher_main(void *arg)
{
    struct ros2fs_publisher *p = arg;
    unsigned idle = 0;

    while (!atomic_load(&p->stop)) {
        struct ros2fs_msg m;

        if (!l.transport_open) {
            l.transport_open = uxr_init_udp_transport(&l.transport, UXR_IPv4, p->config.agent_ip,
                                                      p->config.agent_port);
            if (!l.transport_open) {
                note("cannot open the UDP transport; retrying");
                sleep_ms(RETRY_DELAY_MS);
                continue;
            }
        }
        if (!atomic_load(&p->stats->connected)) {
            if (!open_session(p, &l)) {
                sleep_ms(RETRY_DELAY_MS);
                continue;
            }
            if (recreate_topics(p, &l) > 0) {
                sleep_ms(DISCOVERY_GRACE_MS);
            }
            atomic_store(&p->stats->connected, true);
            atomic_fetch_add(&p->stats->sessions, 1U);
            note("session open with the Agent");
        }
        if (!ros2fs_msgq_pop(p->queue, &m, IDLE_WAIT_MS)) {
            if (++idle >= PING_EVERY_IDLE) {
                idle = 0;
                if (!uxr_ping_agent_session(&l.session, PING_TIMEOUT_MS, 1)) {
                    drop_session(p, "the Agent stopped answering; reopening the session");
                }
            }
            continue;
        }
        idle = 0;
        if (m.topic >= ROS2FS_TOPICS_MAX) {
            atomic_fetch_add(&p->stats->lost, 1UL);
            continue;
        }
        if (!l.created[m.topic]) {
            l.created[m.topic] = create_topic(p, &l, m.topic);
            if (!l.created[m.topic]) {
                atomic_fetch_add(&p->stats->lost, 1UL);
                drop_session(p, "could not create the topic; reopening the session");
                continue;
            }
            l.used[m.topic] = true;
            sleep_ms(DISCOVERY_GRACE_MS);
        }
        if (publish(&l, &m)) {
            atomic_fetch_add(&p->stats->published, 1UL);
        } else {
            atomic_fetch_add(&p->stats->lost, 1UL);
            drop_session(p, "the Agent did not confirm a message; reopening the session");
        }
    }
    if (atomic_load(&p->stats->connected)) {
        if (!uxr_delete_session_retries(&l.session, 1)) {
            note("the Agent did not confirm closing the session");
        }
        atomic_store(&p->stats->connected, false);
    }
    close_transport();
    return NULL;
}

int ros2fs_publisher_start(struct ros2fs_publisher *p)
{
    pthread_attr_t attr;
    struct sched_param param;
    int rc;

    atomic_store(&p->stop, false);
    /* The UDP socket is opened here, in the caller, before ros2fs gives up
     * root, so the order is always the same: a security policy generated
     * from one run then fits every run (DECISIONS.md D17). If it fails, the
     * thread tries again; under that policy the retry runs as non-root and
     * is refused, so ros2fs keeps reporting the failure. */
    l.transport_open =
        uxr_init_udp_transport(&l.transport, UXR_IPv4, p->config.agent_ip, p->config.agent_port);
    if (!l.transport_open) {
        note("cannot open the UDP transport; the publisher thread will retry");
    }
    rc = pthread_attr_init(&attr);
    if (rc != 0) {
        close_transport();
        return rc;
    }
    param.sched_priority = p->config.priority;
    rc = pthread_attr_setinheritsched(&attr, PTHREAD_EXPLICIT_SCHED);
    if (rc == 0) {
        rc = pthread_attr_setschedpolicy(&attr, SCHED_RR);
    }
    if (rc == 0) {
        rc = pthread_attr_setschedparam(&attr, &param);
    }
    if (rc == 0) {
        rc = pthread_create(&p->thread, &attr, publisher_main, p);
    }
    if (rc == 0) {
        atomic_store(&p->started, true);
    } else {
        close_transport();
    }
    ros2fs_must(pthread_attr_destroy(&attr), "pthread_attr_destroy");
    return rc;
}

void ros2fs_publisher_stop(struct ros2fs_publisher *p)
{
    atomic_store(&p->stop, true);
    if (atomic_load(&p->started)) {
        int rc = pthread_join(p->thread, NULL);

        if (rc != 0) {
            (void)fprintf(stderr, "ros2fs: joining the publisher thread: %s\n", strerror(rc));
        }
    }
}
