# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Stands in for NATTEN where its compiled kernels do not exist (Windows).

The NAF upsampler takes one function from NATTEN, `na2d`. Here it runs the kernel emitted from Lean (Na2d.lean,
na2d.slang) through slangpy, checked against NATTEN's own compiled kernel to about 2e-6.
"""
from na2d_slang import na2d as _na2d

__version__ = "0.21.6+lean.na2d"


def na2d(query, key, value, kernel_size, dilation=1, stride=1, **_):
    assert stride == 1, "only stride 1 is implemented"
    return _na2d(query, key, value, kernel_size, dilation)
