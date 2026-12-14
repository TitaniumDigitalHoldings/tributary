/* SPDX-License-Identifier: Apache-2.0 */
/*
 * mcu_sim: a simulated microcontroller, the kind of board micro-ROS runs on
 * (a motor driver, a sensor board). It speaks XRCE-DDS over a serial line,
 * exactly as firmware would, and publishes its motor temperature as a ROS 2
 * std_msgs/msg/Float32 on /mcu/temperature ten times a second.
 *
 * It runs on the host. Its "serial line" is the VM's second UART, which QEMU
 * exposes as a TCP socket; on QNX the same bytes arrive on /dev/ser2, where
 * the Micro XRCE-DDS Agent's serial transport reads them.
 *
 *   mcu_sim <host> <port> [count]
 */
#include <ucdr/microcdr.h>
#include <uxr/client/client.h>

#include <arpa/inet.h>
#include <errno.h>
#include <math.h>
#include <netdb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define STREAM_HISTORY 4
#define BUFFER_SIZE (UXR_CONFIG_SERIAL_TRANSPORT_MTU * STREAM_HISTORY)
#define PERIOD_MS 100
/* A ROS 2 reader misses what a new data writer sends before discovery has
 * matched the two (volatile QoS), so the board waits this long after the
 * Agent confirms its writer before the first reading, like ros2fs's
 * discovery grace (DECISIONS.md D10, D12). */
#define DISCOVERY_GRACE_MS 1000

static int connect_line(const char *host, const char *port)
{
    struct addrinfo hints;
    struct addrinfo *res = NULL;
    int fd = -1;

    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    if (getaddrinfo(host, port, &hints, &res) != 0 || res == NULL) {
        return -1;
    }
    fd = socket(res->ai_family, res->ai_socktype, res->ai_protocol);
    if (fd >= 0 && connect(fd, res->ai_addr, res->ai_addrlen) != 0) {
        (void)close(fd);
        fd = -1;
    }
    freeaddrinfo(res);
    return fd;
}

int main(int argc, char **argv)
{
    static uint8_t out_buffer[BUFFER_SIZE];
    static uint8_t in_buffer[BUFFER_SIZE];
    uxrSerialTransport transport;
    uxrSession session;
    uxrStreamId out;
    uxrObjectId participant = uxr_object_id(0x01, UXR_PARTICIPANT_ID);
    uxrObjectId topic = uxr_object_id(0x01, UXR_TOPIC_ID);
    uxrObjectId publisher = uxr_object_id(0x01, UXR_PUBLISHER_ID);
    uxrObjectId writer = uxr_object_id(0x01, UXR_DATAWRITER_ID);
    uxrQoS_t qos = {.durability = UXR_DURABILITY_VOLATILE,
                    .reliability = UXR_RELIABILITY_RELIABLE,
                    .history = UXR_HISTORY_KEEP_LAST,
                    .depth = 10};
    uint16_t requests[4];
    uint8_t status[4];
    long count;
    long sent = 0;
    int fd;

    if (argc < 3) {
        (void)fprintf(stderr, "usage: %s <host> <port> [count]\n", argv[0]);
        return EXIT_FAILURE;
    }
    count = (argc > 3) ? strtol(argv[3], NULL, 10) : 0;
    fd = connect_line(argv[1], argv[2]);
    if (fd < 0) {
        (void)fprintf(stderr, "mcu_sim: cannot reach the serial line at %s:%s\n", argv[1], argv[2]);
        return EXIT_FAILURE;
    }
    if (!uxr_init_serial_transport(&transport, fd, 0, 1)) {
        (void)fprintf(stderr, "mcu_sim: cannot set up the serial transport\n");
        return EXIT_FAILURE;
    }
    uxr_init_session(&session, &transport.comm, 0x4d435530UL); /* "MCU0" */
    if (!uxr_create_session(&session)) {
        (void)fprintf(stderr, "mcu_sim: no Agent answered on the serial line\n");
        return EXIT_FAILURE;
    }
    out =
        uxr_create_output_reliable_stream(&session, out_buffer, sizeof(out_buffer), STREAM_HISTORY);
    (void)uxr_create_input_reliable_stream(&session, in_buffer, sizeof(in_buffer), STREAM_HISTORY);
    requests[0] =
        uxr_buffer_create_participant_bin(&session, out, participant, 0, "mcu_sim", UXR_REPLACE);
    requests[1] =
        uxr_buffer_create_topic_bin(&session, out, topic, participant, "rt/mcu/temperature",
                                    "std_msgs::msg::dds_::Float32_", UXR_REPLACE);
    requests[2] =
        uxr_buffer_create_publisher_bin(&session, out, publisher, participant, UXR_REPLACE);
    requests[3] =
        uxr_buffer_create_datawriter_bin(&session, out, writer, publisher, topic, qos, UXR_REPLACE);
    if (!uxr_run_session_until_all_status(&session, 2000, requests, status, 4)) {
        (void)fprintf(stderr, "mcu_sim: the Agent refused the entities (%u %u %u %u)\n", status[0],
                      status[1], status[2], status[3]);
        return EXIT_FAILURE;
    }
    /* Keeps the session running (heartbeats, acknowledgements) while it waits. */
    (void)uxr_run_session_time(&session, DISCOVERY_GRACE_MS);
    (void)printf("mcu_sim: publishing /mcu/temperature over the serial line\n");
    while (count == 0 || sent < count) {
        float celsius = (float)(41.0 + 3.0 * sin((double)sent / 20.0));
        ucdrBuffer ub;

        if (uxr_prepare_output_stream(&session, out, writer, &ub, 4) != UXR_INVALID_REQUEST_ID &&
            ucdr_serialize_float(&ub, celsius)) {
            ++sent;
            (void)printf("mcu_sim: %ld %.2f C\n", sent, (double)celsius);
            (void)fflush(stdout);
        }
        (void)uxr_run_session_time(&session, PERIOD_MS);
    }
    (void)uxr_run_session_until_confirm_delivery(&session, 1000);
    (void)uxr_delete_session(&session);
    (void)uxr_close_serial_transport(&transport);
    return EXIT_SUCCESS;
}
