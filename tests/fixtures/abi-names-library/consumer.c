#include "zgeo.h"

#include <stdint.h>
#include <stdio.h>

int main(void) {
  if (zgeo_runtime_initialize(NULL) != ZGEO_RUNTIME_OK) return 2;
  const ZGeoPoint moved = zgeo_translate((ZGeoPoint){ .x = 1, .y = 2 }, 10, 20);
  const ZGeoStatus status = zgeo_classify(-4);
  printf(
    "add=%d answer=%d point=(%d,%d) negative=%s private=%d helper=%d\n",
    zgeo_add(2, 3),
    zgeo_answer(),
    moved.x,
    moved.y,
    status == ZGeoStatus_negative ? "true" : "false",
    zgeo_private_sum(2, 3),
    zgeo_helper_scale(5)
  );
  if (zgeo_runtime_shutdown() != ZGEO_RUNTIME_OK) return 3;
  return 0;
}
