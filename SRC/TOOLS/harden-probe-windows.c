/* Probe of SRC/TOOLS/harden-probe-windows.sh (task 29.25); never shipped. `ok` must end with status 0;
 * `stack` writes past an array on the stack, `fortify` copies too much into an array whose size
 * the compiler knows. Without the hardening flags both go unnoticed or end in some other way. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* A plain loop: no library function that _FORTIFY_SOURCE could check. */
__attribute__((noinline)) static void fill(volatile char *p, size_t n) {
  for (size_t i = 0; i < n; i++) p[i] = 'A';
}

__attribute__((noinline)) static int stack(size_t n) {
  char a[16];
  fill(a, n);
  return a[0];
}

__attribute__((noinline)) static int fortify(const char *from, size_t n) {
  static char a[16]; /* what is too long lands in the program's zeroed data: harmless by itself */
  memcpy(a, from, n);
  return a[0];
}

int main(int argc, char **argv) {
  static char from[64];
  const char *mode = argc > 1 ? argv[1] : "";
  memset(from, 'B', sizeof from);
  size_t n = strcmp(mode, "ok") == 0 ? 8 : 40;
  int r = 0;
  if (strcmp(mode, "fortify") != 0) r += stack(n);
  if (strcmp(mode, "stack") != 0) r += fortify(from, n);
  printf("SURVIVED %d\n", r);
  return 0;
}
