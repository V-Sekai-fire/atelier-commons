# Checks draft-ietf-quic-load-balancers-22 section 5.4.2.4 and appendix B against a pure implementation.
# AES-128-ECB through the openssl command line (no third-party module needed).
import subprocess, sys

def aes_ecb(key: bytes, block: bytes, decrypt: bool = False) -> bytes:
    arguments = ["openssl", "enc", "-aes-128-ecb", "-nopad", "-K", key.hex()]
    if decrypt:
        arguments.append("-d")
    return subprocess.run(arguments, input=block, capture_output=True, check=True).stdout

def expand(length: int, pass_number: int, half: bytes) -> bytes:
    return half + bytes(14 - len(half)) + bytes([length, pass_number])

def xor(a: bytes, b: bytes) -> bytes:
    return bytes(x ^ y for x, y in zip(a, b))

def split(plaintext: bytes):
    length = len(plaintext)
    half_length = (length + 1) // 2
    left = bytearray(plaintext[:half_length])
    right = bytearray(plaintext[length - half_length:])
    if length % 2:
        left[-1] &= 0xF0
        right[0] &= 0x0F
    return bytes(left), bytes(right), half_length

def clear(left: bytes, right: bytes, odd: bool):
    left, right = bytearray(left), bytearray(right)
    if odd:
        left[-1] &= 0xF0
        right[0] &= 0x0F
    return bytes(left), bytes(right)

def join(left: bytes, right: bytes, odd: bool) -> bytes:
    if not odd:
        return left + right
    return left[:-1] + bytes([left[-1] | right[0]]) + right[1:]

def encode(config: int, server_id: bytes, nonce: bytes, key, encode_length: bool = True, planted_control: str = "") -> bytes:
    plaintext = server_id + nonce
    length = len(plaintext)
    first = (config << 5) | (length if encode_length else 0)
    if key is None:
        return bytes([first]) + plaintext
    if length == 16:
        return bytes([first]) + aes_ecb(key, plaintext)
    odd = bool(length % 2)
    left, right, half_length = split(plaintext)
    order = [(1, "r"), (2, "l"), (3, "r"), (4, "l")]
    for pass_number, side in order:
        tag = pass_number if planted_control != "same_pass" else 1
        if side == "r":
            right = xor(right, aes_ecb(key, expand(length, tag, left))[:half_length])
        else:
            left = xor(left, aes_ecb(key, expand(length, tag, right))[:half_length])
        left, right = clear(left, right, odd)
    return bytes([first]) + join(left, right, odd)

def decode_server_id(cid: bytes, server_id_length: int, key) -> bytes:
    body = cid[1:]
    length = len(body)
    if key is None:
        return body[:server_id_length]
    if length == 16:
        return aes_ecb(key, body, decrypt=True)[:server_id_length]
    odd = bool(length % 2)
    left, right, half_length = split(body)
    left = xor(left, aes_ecb(key, expand(length, 4, right))[:half_length]); left, right = clear(left, right, odd)
    right = xor(right, aes_ecb(key, expand(length, 3, left))[:half_length]); left, right = clear(left, right, odd)
    left = xor(left, aes_ecb(key, expand(length, 2, right))[:half_length]); left, right = clear(left, right, odd)
    right = xor(right, aes_ecb(key, expand(length, 1, left))[:half_length]); left, right = clear(left, right, odd)
    return join(left, right, odd)[:server_id_length]

h = bytes.fromhex
failures = 0
def check(name, got: bytes, want: str, must_fail: bool = False):
    global failures
    ok = got.hex() == want
    verdict = "ok" if ok != must_fail else "MISMATCH"
    if ok == must_fail:
        failures += 1
    print(f"{verdict:8} {name}: got {got.hex()} want {want}" + (" (planted control: must differ)" if must_fail else ""))

# 5.4.2.4 worked example (first octet 0x07 given by the draft)
check("5.4.2.4 example", encode(0, h("31441a"), h("9c69c275"), h("fdf726a9893ec05c0632d3956680baf0")), "0767947d29be054a")
# B.1 unencrypted
check("B.1 cr0", encode(0, h("c4605e"), h("4504cc4f"), None), "07c4605e4504cc4f")
key = h("8f95f09245765f80256934e50c66207f")
vectors = [
    (0, "ed793a", "ee080dbf", "0720b1d07b359d3c"),
    (1, "ed793a51d49b8f5fab65", "ee080dbf48", "2fcc381bc74cb4fbad2823a3d1f8fed2"),
    (2, "ed793a51d49b8f5f", "ee080dbf48c0d1e5", "504dd2d05a7b0de9b2b9907afb5ecf8cc3"),
    (3, "ed793a51d49b8f5fab", "ee080dbf48c0d1e55d", "125779c9cc86beb3a3a4a3ca96fce4bfe0cdbc"),
]
for config, server_id, nonce, cid in vectors:
    check(f"B.2 cr{config} encode", encode(config, h(server_id), h(nonce), key), cid)
    check(f"B.2 cr{config} decode", decode_server_id(h(cid), len(server_id) // 2, key), server_id)
# planted control: the pass number left out of the round input must NOT reproduce the vector
check("control same_pass", encode(0, h("ed793a"), h("ee080dbf"), key, planted_control="same_pass"), "0720b1d07b359d3c", must_fail=True)
print("FAIL" if failures else "PASS")
sys.exit(1 if failures else 0)
