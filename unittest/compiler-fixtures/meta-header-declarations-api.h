#pragma once

typedef struct HdrPoint {
  int x;
  int y;
} HdrPoint;

enum HdrColor {
  HDR_RED = 0,
  HDR_BLUE = 2
};

typedef int HdrId;

int hdr_sum(HdrPoint p, HdrId bias);
extern int hdr_total;
