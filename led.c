#include "led.h"
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>

typedef struct __IOHIDEventSystemClient *Client;
typedef struct __IOHIDServiceClient *Service;
extern Client IOHIDEventSystemClientCreateWithType(CFAllocatorRef, uint32_t, CFDictionaryRef);
extern CFArrayRef IOHIDEventSystemClientCopyServices(Client);
extern CFTypeRef IOHIDServiceClientCopyProperty(Service, CFStringRef);
extern Boolean IOHIDServiceClientSetProperty(Service, CFStringRef, CFTypeRef);
extern Boolean IOHIDServiceClientConformsTo(Service, uint32_t page, uint32_t usage);

enum { PASSIVE = 2, MAX = 16, APPLE_USB = 0x05AC, APPLE_BT = 0x004C };
static Client client;
static CFArrayRef services;
static Service boards[MAX];
static int count;

static int number(Service s, CFStringRef key) {
    int value = 0;
    CFTypeRef p = IOHIDServiceClientCopyProperty(s, key);
    if (!p) return 0;
    if (CFGetTypeID(p) == CFNumberGetTypeID()) CFNumberGetValue(p, kCFNumberIntType, &value);
    else if (CFGetTypeID(p) == CFBooleanGetTypeID()) value = CFBooleanGetValue(p);
    CFRelease(p);
    return value;
}

static int used;
static char names[1024];

static int kind(Service s) {
    if (!IOHIDServiceClientConformsTo(s, 1, 6)) return 0;
    if (number(s, CFSTR("Built-In"))) return LED_BUILTIN;
    int vendor = number(s, CFSTR("VendorID"));
    return vendor == APPLE_USB || vendor == APPLE_BT ? LED_EXTERNAL : 0;
}

static void text(Service s, CFStringRef key, const char *fallback, char *out, size_t size) {
    CFTypeRef p = IOHIDServiceClientCopyProperty(s, key);
    if (!p || CFGetTypeID(p) != CFStringGetTypeID()
        || !CFStringGetCString(p, out, (CFIndex)size, kCFStringEncodingUTF8)) strlcpy(out, fallback, size);
    if (p) CFRelease(p);
}

static void addName(Service s, int k) {
    char name[160] = "MacBook keyboard";
    if (k == LED_EXTERNAL) {
        char connection[48];
        text(s, CFSTR("Product"), "External keyboard", name, 96);
        text(s, CFSTR("Transport"), "", connection, sizeof connection);
        strlcat(name, "\t", sizeof name);
        strlcat(name, connection, sizeof name);
    }
    if (strstr(names, name)) return;
    if (names[0]) strlcat(names, "\n", sizeof names);
    strlcat(names, name, sizeof names);
}

int led_refresh(led_target target, bool ignoreExternal) {
    count = 0;
    names[0] = 0;
    if (services) { CFRelease(services); services = NULL; }
    if (client) { CFRelease(client); client = NULL; }
    client = IOHIDEventSystemClientCreateWithType(kCFAllocatorDefault, PASSIVE, NULL);
    if (!client) return 0;
    services = IOHIDEventSystemClientCopyServices(client);
    if (!services) return 0;
    CFIndex total = CFArrayGetCount(services);
    int present = 0;
    for (CFIndex i = 0; i < total; i++) present |= kind((Service)CFArrayGetValueAtIndex(services, i));
    if (ignoreExternal) present &= ~LED_EXTERNAL;
    int wanted = target == LED_AUTO ? (present & LED_EXTERNAL ? LED_EXTERNAL : LED_BUILTIN) : target;
    wanted &= present;
    for (CFIndex i = 0; i < total; i++) {
        Service s = (Service)CFArrayGetValueAtIndex(services, i);
        int k = kind(s);
        if (k & wanted) {
            if (count < MAX) boards[count++] = s;
            addName(s, k);
        } else if (k & used) {
            IOHIDServiceClientSetProperty(s, CFSTR("HIDCapsLockLED"), CFSTR("Auto"));
        }
    }
    used &= wanted;
    return count;
}

const char *led_names(void) { return names; }

void led_set(const char *mode) {
    CFStringRef value = CFStringCreateWithCString(NULL, mode, kCFStringEncodingUTF8);
    for (int i = 0; i < count; i++) {
        used |= kind(boards[i]);
        IOHIDServiceClientSetProperty(boards[i], CFSTR("HIDCapsLockLED"), value);
    }
    CFRelease(value);
}
