/* SPDX-License-Identifier: Apache-2.0 */
/*
 * handoff: the smallest QNX resource manager that never makes its clients
 * wait. It registers /dev/handoff. Each write() is copied into a fixed ring
 * and answered at once; a second thread drains the ring slowly (it stands in
 * for a network or a disk). When the ring is full, a write gets EAGAIN
 * instead of waiting. Codelab: docs/CODELAB.md.
 *
 *   qcc -Vgcc_ntox86_64 -Wall -Wextra -o handoff handoff.c
 *
 * To keep it short, two kinds of call are not checked (RULEBOOK.md 4.9):
 * the pthread calls on the statically initialised mutex and condition
 * variable, which cannot fail with valid, initialised objects, and the calls
 * that only print to the terminal (printf, fflush), whose failure changes
 * nothing this example shows.
 */
#include <sys/iofunc.h>

#include <sys/dispatch.h>

#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#define SLOTS 8      /* messages the ring holds */
#define SLOT_SIZE 64 /* bytes per message */

static struct {
    pthread_mutex_t lock;
    pthread_cond_t nonempty;
    char data[SLOTS][SLOT_SIZE];
    size_t len[SLOTS];
    unsigned head;
    unsigned count;
} ring = {PTHREAD_MUTEX_INITIALIZER, PTHREAD_COND_INITIALIZER, {{0}}, {0}, 0, 0};

/* The slow side: takes one message every 200 ms and prints it. */
static void *drain(void *arg)
{
    (void)arg;
    for (;;) {
        char msg[SLOT_SIZE + 1];
        size_t len;
        struct timespec slow = {0, 200000000L};

        pthread_mutex_lock(&ring.lock);
        while (ring.count == 0) {
            pthread_cond_wait(&ring.nonempty, &ring.lock);
        }
        len = ring.len[ring.head];
        memcpy(msg, ring.data[ring.head], len);
        ring.head = (ring.head + 1) % SLOTS;
        --ring.count;
        pthread_mutex_unlock(&ring.lock);
        msg[len] = '\0';
        printf("handoff: drained \"%s\"\n", msg);
        fflush(stdout);
        /* A signal may cut the sleep short; draining sooner is harmless. */
        (void)nanosleep(&slow, NULL);
    }
    return NULL;
}

/* The fast side: runs in the thread that receives the client's message. */
static int handoff_write(resmgr_context_t *ctp, io_write_t *msg, RESMGR_OCB_T *ocb)
{
    char buf[SLOT_SIZE];
    size_t nbytes;
    int status = iofunc_write_verify(ctp, msg, ocb, NULL);

    if (status != EOK) {
        return status;
    }
    if ((msg->i.xtype & _IO_XTYPE_MASK) != _IO_XTYPE_NONE) {
        return ENOSYS;
    }
    nbytes = (size_t)_IO_WRITE_GET_NBYTES(msg);
    if (nbytes > sizeof(buf)) {
        return EMSGSIZE;
    }
    if (resmgr_msgget(ctp, buf, nbytes, sizeof(msg->i)) != (ssize_t)nbytes) {
        return EFAULT;
    }
    if (nbytes > 0 && buf[nbytes - 1] == '\n') {
        --nbytes; /* echo adds one; keep the stored text clean */
    }
    pthread_mutex_lock(&ring.lock);
    if (ring.count == SLOTS) {
        pthread_mutex_unlock(&ring.lock);
        return EAGAIN; /* full: refuse now rather than make the client wait */
    }
    {
        unsigned slot = (ring.head + ring.count) % SLOTS;

        memcpy(ring.data[slot], buf, nbytes);
        ring.len[slot] = nbytes;
        ++ring.count;
    }
    pthread_cond_signal(&ring.nonempty);
    pthread_mutex_unlock(&ring.lock);
    _IO_SET_WRITE_NBYTES(ctp, (long)_IO_WRITE_GET_NBYTES(msg));
    return EOK;
}

int main(void)
{
    static resmgr_connect_funcs_t connect_funcs;
    static resmgr_io_funcs_t io_funcs;
    static iofunc_attr_t attr;
    resmgr_attr_t rattr;
    dispatch_t *dpp;
    dispatch_context_t *ctp;
    pthread_t worker;

    iofunc_func_init(_RESMGR_CONNECT_NFUNCS, &connect_funcs, _RESMGR_IO_NFUNCS, &io_funcs);
    io_funcs.write = handoff_write;
    iofunc_attr_init(&attr, S_IFCHR | 0222, NULL, NULL);

    dpp = dispatch_create_channel(-1, 0);
    memset(&rattr, 0, sizeof(rattr));
    if (dpp == NULL || resmgr_attach(dpp, &rattr, "/dev/handoff", _FTYPE_ANY, 0, &connect_funcs,
                                     &io_funcs, &attr) == -1) {
        perror("handoff: cannot register /dev/handoff");
        return EXIT_FAILURE;
    }
    if (pthread_create(&worker, NULL, drain, NULL) != 0) {
        fprintf(stderr, "handoff: cannot start the drain thread\n");
        return EXIT_FAILURE;
    }
    printf("handoff: serving /dev/handoff\n");
    fflush(stdout);
    ctp = dispatch_context_alloc(dpp);
    if (ctp == NULL) {
        perror("handoff: dispatch_context_alloc");
        return EXIT_FAILURE;
    }
    for (;;) {
        ctp = dispatch_block(ctp);
        if (ctp == NULL) {
            perror("handoff: dispatch_block");
            return EXIT_FAILURE;
        }
        if (dispatch_handler(ctp) == -1) {
            /* The client already got an error reply; keep serving. */
            fprintf(stderr, "handoff: dispatch_handler failed\n");
        }
    }
}
