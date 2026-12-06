#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <dlfcn.h>

#include "init.hpp"

__attribute__((constructor))
static void preload_init() {
    // Make sure our next exec won't get bugged
    unsetenv("LD_PRELOAD");
    unlink(PRELOAD_LIB);
}

// Reverted to the pre-c9eac0c (28.1 compatible) implementation for Huawei.
//
// c9eac0c replaced this with writing the policy to PRELOAD_POLICY and waiting
// on PRELOAD_ACK. That only works when this symbol successfully overrides the
// one init uses. Huawei/Kirin statically link security_load_policy into the
// init executable, so LD_PRELOAD never takes effect and the policy is loaded
// unpatched -> su is denied and the app reports "Not installed" (issue #9950).
//
// By calling the REAL security_load_policy (resolved with RTLD_NEXT), the
// policy is written through /sys/fs/selinux/load. magiskinit bind-mounts that
// node (see selinux.rs), so both the LD_PRELOAD path and the direct-init path
// converge on the same interception point. This is the "double safety net"
// behavior that works on Huawei.
int security_load_policy(void *data, size_t len) {
    int (*load_policy)(void *, size_t) = dlsym(RTLD_NEXT, "security_load_policy");
    // If the symbol cannot be resolved there is nothing we can do but crash;
    // keep the original behavior of skipping the error check.
    int result = load_policy(data, len);

    // Block until magiskinit has loaded the patched policy. The enforce node
    // is replaced with a FIFO, so this read blocks until magiskinit writes to it.
    int fd = open("/sys/fs/selinux/enforce", O_RDONLY);
    char c;
    read(fd, &c, 1);
    close(fd);

    return result;
}
