#pragma once
#include <stdbool.h>
typedef enum { LED_AUTO = 0, LED_EXTERNAL = 1, LED_BUILTIN = 2, LED_BOTH = 3 } led_target;
int led_refresh(led_target target, bool ignoreExternal);
const char *led_names(void);
void led_set(const char *mode);
