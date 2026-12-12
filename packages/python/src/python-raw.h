/*  python-raw.h -- the CPython stable ABI, compiled as C and not read by x2c

    The bridge runs on every CPython from 3.12: vectorcall and the buffer
    slots entered the stable ABI in that release.
*/

#ifndef X2C_PYTHON_RAW_H
#define X2C_PYTHON_RAW_H

#define Py_LIMITED_API 0x030C0000
#define PY_SSIZE_T_CLEAN
#include <Python.h>

#endif
