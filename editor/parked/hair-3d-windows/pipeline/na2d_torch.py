"""Neighbourhood attention in plain PyTorch, with NATTEN's window rule, for machines without NATTEN's compiled kernels.

na2d(q, k, v, kernel_size, dilation): q and k are [B, H, W, heads, d], v is [B, H, W, heads, dv] (dv may differ
from d). Each query attends to a kernel_size x kernel_size window of keys taken every `dilation` positions; near an
edge the window slides inward instead of being padded, as NATTEN does. Memory is bounded by working on a few rows at
a time. Forward only (no custom backward): it is used for inference.
"""
import torch


def window_start(length, kernel_size, dilation, device):
    """NATTEN's get_window_start for every index of one axis."""
    n = kernel_size // 2
    i = torch.arange(length, device=device)
    if dilation <= 1:
        return (i - n).clamp(min=0) + (i + n >= length) * (length - i - n - 1)
    start = i - n * dilation
    low = start < 0
    high = i + n * dilation >= length
    imodd = i % dilation
    a = (length // dilation) * dilation
    b = length - a
    high_start = torch.where(imodd < b, length - b + imodd - 2 * n * dilation, a + imodd - kernel_size * dilation)
    return torch.where(low, imodd, torch.where(high, high_start, start))


def na2d(q, k, v, kernel_size, dilation=1, scale=None, rows=None):
    B, H, W, heads, d = q.shape
    ks = (kernel_size, kernel_size) if isinstance(kernel_size, int) else tuple(kernel_size)
    dl = (dilation, dilation) if isinstance(dilation, int) else tuple(dilation)
    scale = d ** -0.5 if scale is None else scale
    steps_h = torch.arange(ks[0], device=q.device) * dl[0]
    steps_w = torch.arange(ks[1], device=q.device) * dl[1]
    idx_h = window_start(H, ks[0], dl[0], q.device)[:, None] + steps_h  # [H, kh]
    idx_w = window_start(W, ks[1], dl[1], q.device)[:, None] + steps_w  # [W, kw]
    out = torch.empty(B, H, W, heads, v.shape[-1], dtype=v.dtype, device=v.device)
    if rows is None:  # keep the gathered keys and values of one step near 1 GiB
        per_row = B * W * ks[0] * ks[1] * heads * (d + v.shape[-1]) * q.element_size()
        rows = max(1, min(H, (1 << 30) // max(per_row, 1)))
    for r0 in range(0, H, rows):
        r1 = min(H, r0 + rows)
        hh = idx_h[r0:r1]  # [R, kh]
        # [B, R, W, kh, kw, heads, *]
        kk = k[:, hh[:, None, :, None], idx_w[None, :, None, :]]
        vv = v[:, hh[:, None, :, None], idx_w[None, :, None, :]]
        attn = torch.einsum("brwhd,brwijhd->brwhij", q[:, r0:r1] * scale, kk)
        attn = attn.flatten(-2).softmax(dim=-1).unflatten(-1, ks)
        out[:, r0:r1] = torch.einsum("brwhij,brwijhe->brwhe", attn, vv)
    return out
