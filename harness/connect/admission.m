#import "Shared/Connect/Connect.h"
#import <netinet/in.h>
#import <stdatomic.h>
#import <time.h>
#import <unistd.h>

static dispatch_queue_t destination;
static dispatch_block_t pending;
static int socketsOpened;
static int relayFD;
static dispatch_semaphore_t closed;
static dispatch_semaphore_t firstDiscard;
static _Atomic BOOL flooding;
static ssize_t observedReceive(int fd, struct msghdr *msg, int flags) {
    if (!atomic_load(&flooding)) return recvmsg(fd, msg, flags);
    static BOOL started;
    if (!started) {
        started = YES;
        dispatch_semaphore_signal(firstDiscard);
    }
    msg->msg_flags = MSG_TRUNC;
    return 1;
}
static void hold(dispatch_queue_t queue, dispatch_block_t block) {
    destination = queue;
    pending = block;
}
static int observedSocket(int family, int type, int protocol) {
    socketsOpened++;
    relayFD = socket(family, type, protocol);
    return relayFD;
}
static int observedClose(int fd) {
    int result = close(fd);
    if (!result) dispatch_semaphore_signal(closed);
    return result;
}
static uint64_t clockSeconds = 1;
#define clock_gettime_nsec_np(clock) (clockSeconds * NSEC_PER_SEC)
#define dispatch_async hold
#define socket(...) observedSocket(__VA_ARGS__)
#define close observedClose
#define recvmsg observedReceive
#import "Shared/Connect/SGConnectRelay.m"
#undef recvmsg
#undef close
#undef socket
#undef dispatch_async
#undef clock_gettime_nsec_np

#define REQUIRE(test) do { if (!(test)) { fprintf(stderr, "FAIL: %s\n", #test); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        closed = dispatch_semaphore_create(0);
        int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        struct sockaddr_in address = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
        REQUIRE(bind(fd, (struct sockaddr *)&address, sizeof address) == 0);
        const uint8_t query[] = {0, 1, 0, 0};
        REQUIRE(SGConnectRelayQuery(fd, query, sizeof query) && !pending);
        socklen_t size = sizeof address;
        REQUIRE(getsockname(fd, (struct sockaddr *)&address, &size) == 0);
        SGConnectSetReceiver(@"Kitchen", @[[NSData dataWithBytes:&address length:size]]);
        REQUIRE(SGConnectRelayQuery(fd, query, sizeof query) && pending);
        pending = nil;
        SGConnectSetBehind(YES);
        uint8_t repeat[] = {0, 2, 0, 0};
        clockSeconds += 59;
        REQUIRE(SGConnectRelayQuery(fd, repeat, sizeof repeat) && !pending);
        clockSeconds++;
        REQUIRE(SGConnectRelayQuery(fd, repeat, sizeof repeat) && pending);
        pending = nil;
        SGConnectSetBehind(NO);
        clockSeconds += 3;
        repeat[1]++;
        REQUIRE(SGConnectRelayQuery(fd, repeat, sizeof repeat) && pending);
        pending = nil;
        SGConnectSetDiscoveryActive(NO);
        SGConnectSetDiscoveryActive(YES);
        for (int resume = 0; resume <= 1; resume++) {
            REQUIRE(SGConnectRelayQuery(fd, query, sizeof query) && pending);
            dispatch_block_t old = pending;
            pending = nil;
            SGConnectSetDiscoveryActive(NO);
            if (resume) SGConnectSetDiscoveryActive(YES);
            dispatch_sync(destination, old);
            REQUIRE(socketsOpened == 0);
            SGConnectSetDiscoveryActive(YES);
        }
        REQUIRE(SGConnectRelayQuery(fd, query, sizeof query) && pending);
        dispatch_sync(destination, pending);
        REQUIRE(socketsOpened == 1);
        REQUIRE(getsockname(relayFD, (struct sockaddr *)&address, &size) == 0);
        address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        firstDiscard = dispatch_semaphore_create(0);
        atomic_store(&flooding, YES);
        // One loopback datagram makes the real read source ready. Its receive boundary then supplies only discards.
        REQUIRE(sendto(fd, query, sizeof query, 0, (struct sockaddr *)&address, size) == sizeof query);
        REQUIRE(dispatch_semaphore_wait(firstDiscard, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0);
        dispatch_semaphore_t stopped = dispatch_semaphore_create(0);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            SGConnectSetDiscoveryActive(NO);
            dispatch_semaphore_signal(stopped);
        });
        BOOL stoppedDuringDiscards = !dispatch_semaphore_wait(stopped, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
        atomic_store(&flooding, NO);
        REQUIRE(stoppedDuringDiscards);
        REQUIRE(dispatch_semaphore_wait(closed, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)) == 0);
        close(fd);
        puts("PASS stopped and superseded admissions leave the same question reusable; stop completes during discarded reads");
    }
}
