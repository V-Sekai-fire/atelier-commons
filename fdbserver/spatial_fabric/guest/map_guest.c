/*
 * map_guest.c
 *
 * This source file is part of the V-Sekai fork of FoundationDB.
 *
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

/*
 * The map guest: what the stock map database does in stored procedures, as a freestanding rv64imac program
 * run once per action by map_host.h. The shape is the stock map's version-003 (design/stock/physical.md,
 * celestial.md, terrestrial.md, matrix.md and root.md), and the behaviour is the Lean model's
 * (lean/MapProcedures.lean), action for action: the same checks in the same order with the same numbers and
 * messages, the same object text, the same events.
 *
 * Who may write, and what type an object may have under its parent, are asked of the rules (map_rules.h)
 * through the query call: a celestial or a terrestrial object must not rank above a parent of its own class, a
 * celestial parent of a terrestrial object must be a surface, and a terrestrial parent of a physical object
 * must be a parcel. A query that comes back incomplete fails the action: no answer from a search that was cut
 * short is not a "no".
 *
 * Actions: the nine RMRoot actions, the twenty RMCObject actions, the fourteen RMTObject actions and the eleven
 * RMPObject actions, and three of the host's own that no socket can ask: msf:seed, which writes the root a new
 * stock database holds, and msf:celestial_update and msf:terrestrial_update, the reads `subscribe` runs for
 * those two classes.
 *
 * Where this differs from the stock database, the model's header says why. In short: a string is stored as it
 * was sent; a change of owner succeeds and queues no event; a search finds only what is under the object it
 * names; a terrestrial object's transform is read from its matrix with no two cells exchanged; the per-table
 * logs, which nothing reads, are not kept.
 *
 * No double is computed here: the machine has no floating point. A number is carried as its 64 bits. The host
 * writes its text, reads a number out of text, and does each step of arithmetic, one call a step in the order
 * the stock text writes it. A sine, a cosine and an arcsine are the host's too. A single is carried as the
 * double it widens to.
 *
 * Built freestanding and with no builtins, so the compiler does not turn a loop below into a call to a
 * library that is not there:
 *
 *   clang --target=riscv64 -march=rv64imac -mabi=lp64 -ffreestanding -fno-builtin -nostdlib -nostartfiles \
 *     -static -fuse-ld=lld -O2 \
 *     map_guest.c -o map_guest.elf
 */

typedef unsigned char u8;
typedef unsigned short u16;
typedef unsigned int u32;
typedef unsigned long u64;
typedef long i64;

/* The compiler may call these for a struct copy or a cleared array, and there is no library to hold them. */
void* memcpy(void* destination, const void* source, u64 count) {
	u8* to = (u8*)destination;
	const u8* from = (const u8*)source;
	for (u64 index = 0; index < count; index++) {
		to[index] = from[index];
	}
	return destination;
}

void* memset(void* destination, int value, u64 count) {
	u8* to = (u8*)destination;
	for (u64 index = 0; index < count; index++) {
		to[index] = (u8)value;
	}
	return destination;
}

static i64 host_call(i64 call, i64 a0, i64 a1, i64 a2, i64 a3, i64 a4) {
	register i64 x10 __asm__("a0") = a0;
	register i64 x11 __asm__("a1") = a1;
	register i64 x12 __asm__("a2") = a2;
	register i64 x13 __asm__("a3") = a3;
	register i64 x14 __asm__("a4") = a4;
	register i64 x17 __asm__("a7") = call;
	__asm__ volatile("ecall" : "+r"(x10) : "r"(x11), "r"(x12), "r"(x13), "r"(x14), "r"(x17) : "memory");
	return x10;
}

enum {
	CALL_GET = 1,
	CALL_SET = 2,
	CALL_CLEAR = 3,
	CALL_RANGE = 4,
	CALL_QUERY = 5,
	CALL_NEXT = 6,
	CALL_FORMAT = 8,
	CALL_EVENT = 9,
	CALL_NUMBER = 10,
	CALL_ADD = 11,
	CALL_SUBTRACT = 12,
	CALL_MULTIPLY = 13,
	CALL_DIVIDE = 14,
	CALL_SQUARE_ROOT = 15,
	CALL_COMPARE = 16,
	CALL_SINGLE = 17,
	CALL_SINGLE_SENT = 18,
	CALL_SINE = 19,
	CALL_COSINE = 20,
	CALL_ARCSINE = 21,
	CALL_EXPECT = 22,
	CALL_EXIT = 93
};
enum { CLASS_ROOT = 70, CLASS_CELESTIAL = 71, CLASS_TERRESTRIAL = 72, CLASS_PHYSICAL = 73 };
enum { FLAG_OPEN = 0x01, FLAG_CLOSE = 0x02, FLAG_PARTIAL = 0x10, FLAG_FULL = 0x20 };
enum { SUBTYPE_ATTACHMENT = 255 };
/* The celestial types and the subtype that carry meaning, the two terrestrial types that do, and the kinds of
 * coordinates a terrestrial object is placed by. */
enum {
	CELESTIAL_STAR = 10,
	CELESTIAL_PLANET = 12,
	CELESTIAL_MOON = 14,
	CELESTIAL_DEBRIS = 16,
	CELESTIAL_SATELLITE = 18,
	CELESTIAL_SURFACE = 20,
	CELESTIAL_SUBTYPE_RING = 1
};
enum { TERRESTRIAL_COMMUNITY = 9, TERRESTRIAL_PARCEL = 11 };
enum { COORDINATE_NONE = 0, COORDINATE_CARTESIAN = 1, COORDINATE_CYLINDRICAL = 2, COORDINATE_GEOGRAPHIC = 3 };
enum { COMPARED_LESS = 0, COMPARED_EQUAL = 1, COMPARED_GREATER = 2 };
enum { FIELD_NULL = 0, FIELD_NUMBER = 1, FIELD_STRING = 2 };

/* ---- a growing text ------------------------------------------------------------------------------ */

struct text {
	char* bytes;
	u64 capacity;
	u64 length;
	int overflowed;
};

static void put_bytes(struct text* out, const char* bytes, u64 count) {
	if (count > out->capacity - out->length) {
		out->overflowed = 1;
		return;
	}
	for (u64 index = 0; index < count; index++) {
		out->bytes[out->length + index] = bytes[index];
	}
	out->length += count;
}

static u64 length_of(const char* text) {
	u64 length = 0;
	while (text[length] != 0) {
		length++;
	}
	return length;
}

static void put(struct text* out, const char* text) {
	put_bytes(out, text, length_of(text));
}

static void put_unsigned(struct text* out, u64 value) {
	char digits[24];
	int count = 0;
	do {
		digits[count++] = (char)('0' + value % 10);
		value /= 10;
	} while (value != 0);
	while (count > 0) {
		put_bytes(out, &digits[--count], 1);
	}
}

static void put_signed(struct text* out, i64 value) {
	if (value < 0) {
		put(out, "-");
		put_unsigned(out, (u64)0 - (u64)value);
	} else {
		put_unsigned(out, (u64)value);
	}
}

/* Fixed-width decimal: how a number is written in a key and in a fact, so that order and prefix agree. */
static void put_padded(struct text* out, u64 value, int width) {
	char digits[24];
	for (int index = width - 1; index >= 0; index--) {
		digits[index] = (char)('0' + value % 10);
		value /= 10;
	}
	put_bytes(out, digits, (u64)width);
}

static void put_double(struct text* out, u64 bits) {
	char buffer[64];
	i64 length = host_call(CALL_FORMAT, (i64)bits, (i64)buffer, sizeof(buffer), 0, 0);
	if (length < 0 || length > (i64)sizeof(buffer)) {
		out->overflowed = 1;
		return;
	}
	put_bytes(out, buffer, (u64)length);
}

/* Text placed inside a JSON string, escaped as JavaScript's JSON.stringify escapes it: the quote and the
 * backslash with a backslash, the five control characters that have a short form by that form, and every other
 * byte below 0x20 as \u00XX in lowercase hex. Everything else, UTF-8 included, is written as it is. */
static void put_inside_string(struct text* out, const char* bytes, u64 count) {
	static const char hex[] = "0123456789abcdef";
	for (u64 index = 0; index < count; index++) {
		u8 byte = (u8)bytes[index];
		const char* brief = 0;
		switch (byte) {
		case '"':
			brief = "\\\"";
			break;
		case '\\':
			brief = "\\\\";
			break;
		case '\b':
			brief = "\\b";
			break;
		case '\f':
			brief = "\\f";
			break;
		case '\n':
			brief = "\\n";
			break;
		case '\r':
			brief = "\\r";
			break;
		case '\t':
			brief = "\\t";
			break;
		default:
			break;
		}
		if (brief != 0) {
			put_bytes(out, brief, 2);
		} else if (byte < 0x20) {
			char escape[6] = { '\\', 'u', '0', '0', hex[byte >> 4], hex[byte & 15] };
			put_bytes(out, escape, 6);
		} else {
			put_bytes(out, &bytes[index], 1);
		}
	}
}

static void put_string(struct text* out, const char* bytes, u64 count) {
	put(out, "\"");
	put_inside_string(out, bytes, count);
	put(out, "\"");
}

/* ---- the request ----------------------------------------------------------------------------------- */

struct field {
	const char* name;
	u64 name_length;
	u8 kind;
	u64 bits;
	const char* text;
	u64 text_length;
};

enum { MAXIMUM_FIELDS = 64 };

static i64 request_persona;
static const char* request_action;
static u64 request_action_length;
static struct field request_fields[MAXIMUM_FIELDS];
static u64 request_field_count;

static u64 read_number(const u8* bytes, int width) {
	u64 value = 0;
	for (int index = width - 1; index >= 0; index--) {
		value = (value << 8) | bytes[index];
	}
	return value;
}

static int parse_request(const u8* bytes, u64 length) {
	u64 offset = 0;
	if (length < 16 || bytes[0] != 'M' || bytes[1] != 'S' || bytes[2] != 'F' || bytes[3] != 'Q') {
		return 0;
	}
	request_persona = (i64)read_number(bytes + 4, 8);
	request_action_length = read_number(bytes + 12, 2);
	offset = 14;
	if (length - offset < request_action_length + 2) {
		return 0;
	}
	request_action = (const char*)bytes + offset;
	offset += request_action_length;
	request_field_count = read_number(bytes + offset, 2);
	offset += 2;
	if (request_field_count > MAXIMUM_FIELDS) {
		return 0;
	}
	for (u64 index = 0; index < request_field_count; index++) {
		struct field* entry = &request_fields[index];
		if (length - offset < 2) {
			return 0;
		}
		entry->name_length = read_number(bytes + offset, 2);
		offset += 2;
		if (length - offset < entry->name_length + 1) {
			return 0;
		}
		entry->name = (const char*)bytes + offset;
		offset += entry->name_length;
		entry->kind = bytes[offset++];
		if (entry->kind == FIELD_NUMBER) {
			if (length - offset < 8) {
				return 0;
			}
			entry->bits = read_number(bytes + offset, 8);
			offset += 8;
		} else if (entry->kind == FIELD_STRING) {
			if (length - offset < 4) {
				return 0;
			}
			entry->text_length = read_number(bytes + offset, 4);
			offset += 4;
			if (length - offset < entry->text_length) {
				return 0;
			}
			entry->text = (const char*)bytes + offset;
			offset += entry->text_length;
		} else if (entry->kind != FIELD_NULL) {
			return 0;
		}
	}
	return offset == length;
}

static int same_text(const char* left, u64 left_length, const char* right) {
	u64 right_length = length_of(right);
	if (left_length != right_length) {
		return 0;
	}
	for (u64 index = 0; index < left_length; index++) {
		if (left[index] != right[index]) {
			return 0;
		}
	}
	return 1;
}

static const struct field* find_field(const char* name) {
	for (u64 index = 0; index < request_field_count; index++) {
		if (same_text(request_fields[index].name, request_fields[index].name_length, name)) {
			return &request_fields[index];
		}
	}
	return 0;
}

/* ---- from a member to a procedure's parameter ---------------------------------------------------------- */

/* The type of a procedure's parameter. A member is of the type JavaScript's `typeof` gives it and nothing is
 * converted: a number is taken for a number, a string for a text, and null for either. A number for an integer
 * is rounded, a half going away from zero. What does not fit the type makes the request unusable. */
enum { KIND_BIG_INTEGER, KIND_SMALL_INTEGER, KIND_TINY_INTEGER, KIND_DOUBLE, KIND_SINGLE, KIND_TEXT };

struct parameter {
	const char* name;
	u8 kind;
	u16 limit; /* a text's width in characters */
};

struct value {
	int is_null;
	i64 integer;
	u64 bits;
	const char* text;
	u64 text_length;
};

static int request_unusable;

/* The one whole number the database holds that the stock service cannot send it as a number. */
static const i64 MOST_NEGATIVE = (i64)((u64)1 << 63);

/* The nearest integer to a double. 0 when it is outside a signed 64-bit integer. */
static int round_double(u64 bits, i64* rounded) {
	int negative = (bits >> 63) != 0;
	u64 exponent = (bits >> 52) & 0x7FF;
	u64 mantissa = bits & (((u64)1 << 52) - 1);
	u64 magnitude = 0;
	if (exponent == 0x7FF) {
		return 0;
	}
	if (exponent != 0) {
		mantissa |= (u64)1 << 52;
		if (exponent >= 1075) {
			u64 shift = exponent - 1075;
			if (shift > 11) {
				return 0;
			}
			magnitude = mantissa << shift;
		} else {
			u64 shift = 1075 - exponent;
			if (shift <= 53) {
				magnitude = (shift == 53 ? 0 : mantissa >> shift) + ((mantissa >> (shift - 1)) & 1);
			}
		}
	}
	if (magnitude > ((u64)1 << 63) || (!negative && magnitude == ((u64)1 << 63))) {
		return 0;
	}
	*rounded = negative ? (i64)((u64)0 - magnitude) : (i64)magnitude;
	return 1;
}

#ifdef MAP_GUEST_PLANT_COERCED_STRING
static u64 digits_at(const char* text, u64 length, u64 from) {
	u64 count = 0;
	while (from + count < length && text[from + count] >= '0' && text[from + count] <= '9') {
		count++;
	}
	return count;
}

/* 1 when the text is a number as JSON writes one, leading zeros allowed: a minus sign, digits, a fraction, an
 * exponent, with nothing before or after. */
static int is_decimal(const char* text, u64 length) {
	u64 offset = 0;
	if (offset < length && text[offset] == '-') {
		offset++;
	}
	u64 count = digits_at(text, length, offset);
	offset += count;
	if (count == 0) {
		return 0;
	}
	if (offset < length && text[offset] == '.') {
		offset++;
		count = digits_at(text, length, offset);
		offset += count;
		if (count == 0) {
			return 0;
		}
	}
	if (offset < length && (text[offset] == 'e' || text[offset] == 'E')) {
		offset++;
		if (offset < length && (text[offset] == '-' || text[offset] == '+')) {
			offset++;
		}
		count = digits_at(text, length, offset);
		offset += count;
		if (count == 0) {
			return 0;
		}
	}
	return offset == length;
}
#endif

static u64 count_characters(const char* bytes, u64 length) {
	u64 characters = 0;
	for (u64 index = 0; index < length; index++) {
		if (((u8)bytes[index] & 0xC0) != 0x80) {
			characters++;
		}
	}
	return characters;
}

/* The single nearest a double, as the double it widens to. 0 when it is too large for a single. */
static int to_single(u64 bits, u64* single) {
	u8 narrowed[8];
	if (host_call(CALL_SINGLE, (i64)bits, (i64)narrowed, 0, 0, 0) != 0) {
		return 0;
	}
	*single = read_number(narrowed, 8);
	return 1;
}

/* One member as one parameter. 0 when the member is missing or does not fit the parameter's type. */
static int convert(const struct parameter* parameter, struct value* value) {
	const struct field* entry = find_field(parameter->name);
	value->is_null = 0;
	value->integer = 0;
	value->bits = 0;
	value->text = "";
	value->text_length = 0;
	if (entry == 0) {
		return 0;
	}
	if (entry->kind == FIELD_NULL) {
		value->is_null = 1;
		return 1;
	}
	if (parameter->kind == KIND_TEXT) {
		if (entry->kind != FIELD_STRING) {
			return 0;
		}
		value->text = entry->text;
		value->text_length = entry->text_length;
		return count_characters(value->text, value->text_length) <= parameter->limit;
	}
	u64 bits = entry->bits;
	if (entry->kind == FIELD_STRING) {
#ifdef MAP_GUEST_PLANT_COERCED_STRING
		/* The planted defect: a string that writes a number is read as that number, as the stock database
		 * reads it. */
		u8 read[8];
		if (!is_decimal(entry->text, entry->text_length) ||
		    host_call(CALL_NUMBER, (i64)entry->text, (i64)entry->text_length, (i64)read, 0, 0) != 0) {
			return 0;
		}
		bits = read_number(read, 8);
#else
		return 0;
#endif
	}
	if (parameter->kind == KIND_DOUBLE) {
		value->bits = bits;
		return 1;
	}
	if (parameter->kind == KIND_SINGLE) {
		/* A FLOAT column. A number too large for one is refused by the database. */
		return to_single(bits, &value->bits);
	}
	i64 rounded = 0;
	if (!round_double(bits, &rounded)) {
		return 0;
	}
	/* The stock service sends a number as JavaScript writes it, and it writes the double -2^63 as
	 * -9223372036854776000, which no parameter holds. So no integer here is ever the most negative one. */
	if (rounded == MOST_NEGATIVE) {
		return 0;
	}
	if (parameter->kind == KIND_SMALL_INTEGER && (rounded < -32768 || rounded > 32767)) {
		return 0;
	}
	if (parameter->kind == KIND_TINY_INTEGER && (rounded < 0 || rounded > 255)) {
		return 0;
	}
	value->integer = rounded;
	return 1;
}

static void convert_all(const struct parameter* parameters, int count, struct value* values) {
	for (int index = 0; index < count; index++) {
		if (!convert(&parameters[index], &values[index])) {
			request_unusable = 1;
		}
	}
}

/* ---- numbers ---------------------------------------------------------------------------------------- */

/* A double is its 64 bits here, and the host does every step of arithmetic: one call a step, each rounded to
 * the nearest double, so a sum of products is worked in exactly the order it is written in. A step whose
 * result is not finite, a division by zero and a root of a negative number are what the database refuses;
 * `number_refused` is set, every later step gives zero, and the caller answers as the database does. */
static const u64 DOUBLE_ZERO = 0;
static const u64 DOUBLE_ONE = 0x3FF0000000000000;
static const u64 DOUBLE_TWO = 0x4000000000000000;
static const u64 DOUBLE_FOUR = 0x4010000000000000;
static const u64 DOUBLE_HALF_TURN = 0x4066800000000000; /* 180 */
static const u64 DOUBLE_SIGN = 0x8000000000000000;
/* The double nearest pi over 180: an angle in degrees times this is the angle in radians, in one step. */
static const u64 DOUBLE_RADIANS_PER_DEGREE = 0x3F91DF46A2529D39;
/* The radius every search measures on, whatever the object searched: 6371000. */
static const u64 DOUBLE_SEARCH_RADIUS = 0x41584DAE00000000;

static int number_refused;

static u64 work(i64 call, u64 left, u64 right) {
	u8 result[8];
	if (number_refused || host_call(call, (i64)left, (i64)right, (i64)result, 0, 0) != 0) {
		number_refused = 1;
		return 0;
	}
	return read_number(result, 8);
}

static u64 add(u64 left, u64 right) {
	return work(CALL_ADD, left, right);
}

static u64 subtract(u64 left, u64 right) {
	return work(CALL_SUBTRACT, left, right);
}

static u64 multiply(u64 left, u64 right) {
	return work(CALL_MULTIPLY, left, right);
}

static u64 divide(u64 left, u64 right) {
	return work(CALL_DIVIDE, left, right);
}

static u64 square_root(u64 number) {
	return work(CALL_SQUARE_ROOT, number, 0);
}

/* A sine, a cosine or an arcsine, each the double nearest the true value. Where the host has no answer the step
 * is refused like any other, and the action is answered as one the database refuses. No action asks for one
 * there: an angle is held to half a turn either way before its sine is asked for, and a chord to the diameter. */
static u64 work_angle(i64 call, u64 number) {
	u8 result[8];
	if (number_refused || host_call(call, (i64)number, (i64)result, 0, 0, 0) != 0) {
		number_refused = 1;
		return 0;
	}
	return read_number(result, 8);
}

static int is_greater(u64 left, u64 right) {
	return host_call(CALL_COMPARE, (i64)left, (i64)right, 0, 0, 0) == COMPARED_GREATER;
}

static int is_less(u64 left, u64 right) {
	return host_call(CALL_COMPARE, (i64)left, (i64)right, 0, 0, 0) == COMPARED_LESS;
}

static int is_zero(u64 bits) {
	return (bits << 1) == 0;
}

static int is_negative(u64 bits) {
	/* Below zero, which minus zero is not. */
	return (bits >> 63) != 0 && !is_zero(bits);
}

static int is_positive(u64 bits) {
	return (bits >> 63) == 0 && !is_zero(bits);
}

static u64 negate(u64 bits) {
	return is_zero(bits) ? DOUBLE_ZERO : bits ^ DOUBLE_SIGN;
}

/* The nearest integer to a double that is not negative, a half going to the even one. 0 when it is outside a
 * signed 64-bit integer. */
static int round_half_even(u64 bits, i64* rounded) {
	u64 exponent = (bits >> 52) & 0x7FF;
	u64 mantissa = bits & (((u64)1 << 52) - 1);
	u64 whole = 0;
	if (exponent == 0x7FF || is_negative(bits)) {
		return 0;
	}
	if (exponent != 0) {
		mantissa |= (u64)1 << 52;
		if (exponent >= 1075) {
			if (exponent - 1075 > 10) {
				return 0;
			}
			whole = mantissa << (exponent - 1075);
		} else if (1075 - exponent < 64) {
			u64 shift = 1075 - exponent;
			u64 remainder = mantissa & (((u64)1 << shift) - 1);
			u64 half = (u64)1 << (shift - 1);
			whole = mantissa >> shift;
			if (remainder > half || (remainder == half && (whole & 1) != 0)) {
				whole++;
			}
		}
	}
	*rounded = (i64)whole;
	return 1;
}

/* The largest whole colour the stock text can be made for: it is put in a 32-bit integer first. */
static int color_too_large(u64 bits) {
	i64 whole = 0;
	return !round_half_even(bits, &whole) || whole > 2147483647;
}

/* ---- errors ---------------------------------------------------------------------------------------- */

enum { MAXIMUM_ERRORS = 64 };

/* A message is a subject and what is wrong with it, as "Bound_dX" and " is invalid". */
struct error {
	i64 code;
	const char* subject;
	u64 subject_length;
	const char* rest;
};

static struct error errors[MAXIMUM_ERRORS];
static u64 error_count;
static int action_failed; /* something no error row describes: the answer is the bare failure */
static int layout_unknown; /* a stored row could not be read: the action has failed, and its answer says why */
static const char* bare_answer; /* an answer the service gives without asking the database */

static void add_error_bytes(i64 code, const char* subject, u64 subject_length, const char* rest) {
	if (error_count >= MAXIMUM_ERRORS) {
		action_failed = 1;
		return;
	}
	errors[error_count].code = code;
	errors[error_count].subject = subject;
	errors[error_count].subject_length = subject_length;
	errors[error_count].rest = rest;
	error_count++;
}

static void add_error(i64 code, const char* subject, const char* rest) {
	add_error_bytes(code, subject, length_of(subject), rest);
}

/* ---- keys ------------------------------------------------------------------------------------------- */

/* One string element of a FoundationDB tuple: 0x02, the bytes with 0x00 written 0x00 0xFF, 0x00. */
static void put_element(struct text* key, const char* bytes, u64 count) {
	put_bytes(key, "\x02", 1);
	for (u64 index = 0; index < count; index++) {
		put_bytes(key, &bytes[index], 1);
		if (bytes[index] == 0) {
			put_bytes(key, "\xff", 1);
		}
	}
	put_bytes(key, "\x00", 1);
}

static void put_word(struct text* key, const char* word) {
	put_element(key, word, length_of(word));
}

static void put_number_element(struct text* key, u64 value, int width) {
	char digits[24];
	struct text number = { digits, sizeof(digits), 0, 0 };
	put_padded(&number, value, width);
	put_element(key, digits, number.length);
}

static struct text make_text(char* bytes, u64 capacity) {
	struct text made = { bytes, capacity, 0, 0 };
	return made;
}

static void object_key(struct text* key, u64 object_class, u64 index) {
	put_word(key, "msf");
	put_word(key, "object");
	put_number_element(key, object_class, 2);
	put_number_element(key, index, 20);
}

static void child_prefix(struct text* key, u64 parent_class, u64 parent_index, u64 child_class) {
	put_word(key, "msf");
	put_word(key, "child");
	put_number_element(key, parent_class, 2);
	put_number_element(key, parent_index, 20);
	put_number_element(key, child_class, 2);
}

/* "<class>:<index>", the name an object goes by in facts. */
static u64 object_name(char* bytes, u64 object_class, u64 index) {
	struct text name = make_text(bytes, 32);
	put_padded(&name, object_class, 2);
	put(&name, ":");
	put_padded(&name, index, 20);
	return name.length;
}

/* A fact is two rows, and both are written or cleared together. */
static void write_fact(int present,
                       const char* relation,
                       const char* first,
                       u64 first_length,
                       const char* second,
                       u64 second_length) {
	char bytes[256];
	struct text forward = make_text(bytes, sizeof(bytes));
	put_word(&forward, "edb");
	put_word(&forward, relation);
	put_element(&forward, first, first_length);
	put_element(&forward, second, second_length);
	host_call(present ? CALL_SET : CALL_CLEAR, (i64)bytes, (i64)forward.length, (i64)bytes, 0, 0);
	struct text reverse = make_text(bytes, sizeof(bytes));
	put_word(&reverse, "edbr");
	put_word(&reverse, relation);
	put_element(&reverse, second, second_length);
	put_element(&reverse, first, first_length);
	host_call(present ? CALL_SET : CALL_CLEAR, (i64)bytes, (i64)reverse.length, (i64)bytes, 0, 0);
}

static void write_number_fact(int present, const char* relation, const char* name, u64 name_length, u64 value) {
	char digits[8];
	struct text number = make_text(digits, sizeof(digits));
	put_padded(&number, value, 3);
	write_fact(present, relation, name, name_length, digits, number.length);
}

/* ---- a counter: read, add one, write back. Returns the value before, or `first` when there is none. */
/* Set by an action that is refused after the database has given a new row its index: the index, and nothing
 * else the action wrote, is kept. */
static int index_used;

static u64 take_counter(const char* word, u64 scope, int scope_width, u64 first) {
	char key_bytes[96];
	char value[24];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	put_word(&key, "msf");
	put_word(&key, word);
	if (scope_width > 0) {
		put_number_element(&key, scope, scope_width);
	}
	u64 current = first;
	i64 length = host_call(CALL_GET, (i64)key_bytes, (i64)key.length, (i64)value, sizeof(value), 0);
	if (length == 20) {
		current = 0;
		for (int index = 0; index < 20; index++) {
			current = current * 10 + (u64)(value[index] - '0');
		}
	}
	struct text next = make_text(value, sizeof(value));
	put_padded(&next, current + 1, 20);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)value, (i64)next.length, 0);
	return current;
}

/* Where this map's own indexes begin: 1, unless the map is laid over an upstream origin, whose indexes it
 * must not take. The base is a key the operator sets, twenty digits. */
static u64 index_base(void) {
	char key_bytes[64];
	char value[24];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	put_word(&key, "msf");
	put_word(&key, "index_base");
	i64 length = host_call(CALL_GET, (i64)key_bytes, (i64)key.length, (i64)value, sizeof(value), 0);
	if (length != 20) {
		return 1;
	}
	u64 base = 0;
	for (int index = 0; index < 20; index++) {
		base = base * 10 + (u64)(value[index] - '0');
	}
	return base;
}

/* ---- rows: the columns of the stock tables RMRoot and RMPObject, in their order ----------------------------- */

struct root_row {
	u64 parent_class;
	u64 parent_index;
	u64 event_count;
	u64 flags;
	i64 owner;
	char name[200];
	u64 name_length;
};

struct physical_row {
	u64 parent_class;
	u64 parent_index;
	u64 event_count;
	u64 flags;
	u64 type;
	u64 subtype;
	u64 fiction;
	u64 movable;
	i64 owner;
	i64 resource;
	u64 transform[10];
	u64 bound[3];
	char name[200];
	u64 name_length;
	char resource_name[200];
	u64 resource_name_length;
	char reference[520];
	u64 reference_length;
};

static void put_raw(struct text* out, u64 value, int width) {
	for (int index = 0; index < width; index++) {
		char byte = (char)(value >> (8 * index));
		put_bytes(out, &byte, 1);
	}
}

static void put_counted(struct text* out, const char* bytes, u64 count) {
	put_raw(out, count, 2);
	put_bytes(out, bytes, count);
}

struct reader {
	const u8* bytes;
	u64 length;
	u64 offset;
	int failed;
};

static u64 take_raw(struct reader* in, int width) {
	if (in->length - in->offset < (u64)width) {
		in->failed = 1;
		return 0;
	}
	u64 value = read_number(in->bytes + in->offset, width);
	in->offset += (u64)width;
	return value;
}

static u64 take_counted(struct reader* in, char* bytes, u64 capacity) {
	u64 count = take_raw(in, 2);
	if (in->failed || count > capacity || in->length - in->offset < count) {
		in->failed = 1;
		return 0;
	}
	for (u64 index = 0; index < count; index++) {
		bytes[index] = (char)in->bytes[in->offset + index];
	}
	in->offset += count;
	return count;
}

static char row_bytes[4096];

/* The first byte of an object's row, which says how the rest is laid out: a change to what write_root,
 * write_celestial, write_terrestrial or write_physical writes takes the next number. A row from before rows had
 * the byte begins with its parent's class, so 0 and 70 to 73 are not to be used. */
enum { ROW_LAYOUT = 1 };

static struct text begin_row(void) {
	struct text row = make_text(row_bytes, sizeof(row_bytes));
	put_raw(&row, ROW_LAYOUT, 1);
	return row;
}

/* The row of `length` bytes just read into row_bytes, past its layout. A row longer than that is not one of ours,
 * and nothing of it is read. */
static struct reader open_row(u64 length) {
	struct reader in = { (const u8*)row_bytes, length <= sizeof(row_bytes) ? length : 0, 0, 0 };
	u64 layout = take_raw(&in, 1);
#ifdef MAP_GUEST_PLANT_ANY_LAYOUT
	layout = ROW_LAYOUT;
#endif
	if (layout != ROW_LAYOUT) {
		in.failed = 1;
	}
	return in;
}

/* 1 when a row held all its columns and nothing after them. Any other row was written by a program that lays rows
 * out another way: the action fails and says so, and as a failed action writes nothing, the row stays as it is. */
static int row_is_whole(const struct reader* in) {
#ifdef MAP_GUEST_PLANT_ANY_LAYOUT
	/* The planted build: whatever the bytes give is taken. */
	if (!in->failed) {
		return 1;
	}
#else
	if (!in->failed && in->offset == in->length) {
		return 1;
	}
#endif
	action_failed = 1;
	layout_unknown = 1;
	return 0;
}

static void write_root(u64 index, const struct root_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_ROOT, index);
	struct text value = begin_row();
	put_raw(&value, row->parent_class, 2);
	put_raw(&value, row->parent_index, 8);
	put_raw(&value, row->event_count, 8);
	put_raw(&value, row->flags, 2);
	put_counted(&value, row->name, row->name_length);
	put_raw(&value, (u64)row->owner, 8);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, (i64)value.length, 0);
}

/* 1 when read, 0 when there is no such root. */
static int read_root(u64 index, struct root_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_ROOT, index);
	i64 length = host_call(CALL_GET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, sizeof(row_bytes), 0);
	if (length < 0) {
		return 0;
	}
	struct reader in = open_row((u64)length);
	row->parent_class = take_raw(&in, 2);
	row->parent_index = take_raw(&in, 8);
	row->event_count = take_raw(&in, 8);
	row->flags = take_raw(&in, 2);
	row->name_length = take_counted(&in, row->name, sizeof(row->name));
	row->owner = (i64)take_raw(&in, 8);
	return row_is_whole(&in);
}

static void write_physical(u64 index, const struct physical_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_PHYSICAL, index);
	struct text value = begin_row();
	put_raw(&value, row->parent_class, 2);
	put_raw(&value, row->parent_index, 8);
	put_raw(&value, row->event_count, 8);
	put_raw(&value, row->flags, 2);
	put_counted(&value, row->name, row->name_length);
	put_raw(&value, row->type, 1);
	put_raw(&value, row->subtype, 1);
	put_raw(&value, row->fiction, 1);
	put_raw(&value, row->movable, 1);
	put_raw(&value, (u64)row->owner, 8);
	put_raw(&value, (u64)row->resource, 8);
	put_counted(&value, row->resource_name, row->resource_name_length);
	put_counted(&value, row->reference, row->reference_length);
	for (int part = 0; part < 10; part++) {
		put_raw(&value, row->transform[part], 8);
	}
	for (int part = 0; part < 3; part++) {
		put_raw(&value, row->bound[part], 8);
	}
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, (i64)value.length, 0);
}

static int read_physical(u64 index, struct physical_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_PHYSICAL, index);
	i64 length = host_call(CALL_GET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, sizeof(row_bytes), 0);
	if (length < 0) {
		return 0;
	}
	struct reader in = open_row((u64)length);
	row->parent_class = take_raw(&in, 2);
	row->parent_index = take_raw(&in, 8);
	row->event_count = take_raw(&in, 8);
	row->flags = take_raw(&in, 2);
	row->name_length = take_counted(&in, row->name, sizeof(row->name));
	row->type = take_raw(&in, 1);
	row->subtype = take_raw(&in, 1);
	row->fiction = take_raw(&in, 1);
	row->movable = take_raw(&in, 1);
	row->owner = (i64)take_raw(&in, 8);
	row->resource = (i64)take_raw(&in, 8);
	row->resource_name_length = take_counted(&in, row->resource_name, sizeof(row->resource_name));
	row->reference_length = take_counted(&in, row->reference, sizeof(row->reference));
	for (int part = 0; part < 10; part++) {
		row->transform[part] = take_raw(&in, 8);
	}
	for (int part = 0; part < 3; part++) {
		row->bound[part] = take_raw(&in, 8);
	}
	return row_is_whole(&in);
}

/* The five properties of a celestial row, in the table's order. Each is a single, held as the double it widens
 * to. The last two are an orbit's axis while the row holds an orbit. */
enum { PROPERTY_MASS, PROPERTY_GRAVITY, PROPERTY_COLOR, PROPERTY_BRIGHTNESS, PROPERTY_REFLECTIVITY, PROPERTY_COUNT };

/* A row of RMCObject. The three numbers of the position, the period, the origin, the two of `orbit_spin` and the
 * last two properties together hold one of five placements (design/stock/celestial.md 1.2). */
struct celestial_row {
	u64 parent_class;
	u64 parent_index;
	u64 event_count;
	u64 flags;
	u64 type;
	u64 subtype;
	u64 fiction;
	i64 owner;
	i64 resource;
	u64 transform[10];
	i64 period;
	i64 origin;
	u64 orbit_spin[2];
	u64 bound[3];
	u64 properties[PROPERTY_COUNT];
	char name[200];
	u64 name_length;
	char resource_name[200];
	u64 resource_name_length;
	char reference[520];
	u64 reference_length;
};

/* A row of RMTObject. Its coordinates and its matrix are rows of their own. */
struct terrestrial_row {
	u64 parent_class;
	u64 parent_index;
	u64 event_count;
	u64 flags;
	u64 type;
	u64 subtype;
	u64 fiction;
	i64 owner;
	i64 resource;
	u64 transform[10];
	u64 bound[3];
	u64 properties[4]; /* lock to ground, youth, adult, avatar */
	char name[200];
	u64 name_length;
	char resource_name[200];
	u64 resource_name_length;
	char reference[520];
	u64 reference_length;
};

static void put_raw_list(struct text* out, const u64* values, int count, int width) {
	for (int part = 0; part < count; part++) {
		put_raw(out, values[part], width);
	}
}

static void take_raw_list(struct reader* in, u64* values, int count, int width) {
	for (int part = 0; part < count; part++) {
		values[part] = take_raw(in, width);
	}
}

static void write_celestial(u64 index, const struct celestial_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_CELESTIAL, index);
	struct text value = begin_row();
	put_raw(&value, row->parent_class, 2);
	put_raw(&value, row->parent_index, 8);
	put_raw(&value, row->event_count, 8);
	put_raw(&value, row->flags, 2);
	put_counted(&value, row->name, row->name_length);
	put_raw(&value, row->type, 1);
	put_raw(&value, row->subtype, 1);
	put_raw(&value, row->fiction, 1);
	put_raw(&value, (u64)row->owner, 8);
	put_raw(&value, (u64)row->resource, 8);
	put_counted(&value, row->resource_name, row->resource_name_length);
	put_counted(&value, row->reference, row->reference_length);
	put_raw_list(&value, row->transform, 10, 8);
	put_raw(&value, (u64)row->period, 8);
	put_raw(&value, (u64)row->origin, 8);
	put_raw_list(&value, row->orbit_spin, 2, 8);
	put_raw_list(&value, row->bound, 3, 8);
	put_raw_list(&value, row->properties, PROPERTY_COUNT, 8);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, (i64)value.length, 0);
}

static int read_celestial(u64 index, struct celestial_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_CELESTIAL, index);
	i64 length = host_call(CALL_GET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, sizeof(row_bytes), 0);
	if (length < 0) {
		return 0;
	}
	struct reader in = open_row((u64)length);
	row->parent_class = take_raw(&in, 2);
	row->parent_index = take_raw(&in, 8);
	row->event_count = take_raw(&in, 8);
	row->flags = take_raw(&in, 2);
	row->name_length = take_counted(&in, row->name, sizeof(row->name));
	row->type = take_raw(&in, 1);
	row->subtype = take_raw(&in, 1);
	row->fiction = take_raw(&in, 1);
	row->owner = (i64)take_raw(&in, 8);
	row->resource = (i64)take_raw(&in, 8);
	row->resource_name_length = take_counted(&in, row->resource_name, sizeof(row->resource_name));
	row->reference_length = take_counted(&in, row->reference, sizeof(row->reference));
	take_raw_list(&in, row->transform, 10, 8);
	row->period = (i64)take_raw(&in, 8);
	row->origin = (i64)take_raw(&in, 8);
	take_raw_list(&in, row->orbit_spin, 2, 8);
	take_raw_list(&in, row->bound, 3, 8);
	take_raw_list(&in, row->properties, PROPERTY_COUNT, 8);
	return row_is_whole(&in);
}

static void write_terrestrial(u64 index, const struct terrestrial_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_TERRESTRIAL, index);
	struct text value = begin_row();
	put_raw(&value, row->parent_class, 2);
	put_raw(&value, row->parent_index, 8);
	put_raw(&value, row->event_count, 8);
	put_raw(&value, row->flags, 2);
	put_counted(&value, row->name, row->name_length);
	put_raw(&value, row->type, 1);
	put_raw(&value, row->subtype, 1);
	put_raw(&value, row->fiction, 1);
	put_raw(&value, (u64)row->owner, 8);
	put_raw(&value, (u64)row->resource, 8);
	put_counted(&value, row->resource_name, row->resource_name_length);
	put_counted(&value, row->reference, row->reference_length);
	put_raw_list(&value, row->transform, 10, 8);
	put_raw_list(&value, row->bound, 3, 8);
	put_raw_list(&value, row->properties, 4, 1);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, (i64)value.length, 0);
}

static int read_terrestrial(u64 index, struct terrestrial_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_TERRESTRIAL, index);
	i64 length = host_call(CALL_GET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, sizeof(row_bytes), 0);
	if (length < 0) {
		return 0;
	}
	struct reader in = open_row((u64)length);
	row->parent_class = take_raw(&in, 2);
	row->parent_index = take_raw(&in, 8);
	row->event_count = take_raw(&in, 8);
	row->flags = take_raw(&in, 2);
	row->name_length = take_counted(&in, row->name, sizeof(row->name));
	row->type = take_raw(&in, 1);
	row->subtype = take_raw(&in, 1);
	row->fiction = take_raw(&in, 1);
	row->owner = (i64)take_raw(&in, 8);
	row->resource = (i64)take_raw(&in, 8);
	row->resource_name_length = take_counted(&in, row->resource_name, sizeof(row->resource_name));
	row->reference_length = take_counted(&in, row->reference, sizeof(row->reference));
	take_raw_list(&in, row->transform, 10, 8);
	take_raw_list(&in, row->bound, 3, 8);
	take_raw_list(&in, row->properties, 4, 1);
	return row_is_whole(&in);
}

/* The three rows a terrestrial object has beside its own: RMTSubsurface, the kind of its coordinates and the
 * three of them, and its two rows of RMTMatrix, each sixteen cells by rows: its matrix, and the inverse of it,
 * which the stock database keeps under the index negated. */
static void geometry_key(struct text* key, const char* word, const char* sign, u64 index) {
	char digits[24];
	struct text number = make_text(digits, sizeof(digits));
	put(&number, sign);
	put_padded(&number, index, 20);
	put_word(key, "msf");
	put_word(key, word);
	put_element(key, digits, number.length);
}

static void write_matrix(u64 index, const char* sign, const u64* cells) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	geometry_key(&key, "matrix", sign, index);
	struct text value = make_text(row_bytes, sizeof(row_bytes));
	put_raw_list(&value, cells, 16, 8);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, (i64)value.length, 0);
}

/* 1 when read, 0 when the object has no such matrix. */
static int read_matrix(u64 index, const char* sign, u64* cells) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	geometry_key(&key, "matrix", sign, index);
	i64 length = host_call(CALL_GET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, sizeof(row_bytes), 0);
	if (length != 16 * 8) {
		return 0;
	}
	struct reader in = { (const u8*)row_bytes, (u64)length, 0, 0 };
	take_raw_list(&in, cells, 16, 8);
	return 1;
}

static void write_geometry(u64 index, u64 coordinate, const u64* coordinates, const u64* cells, const u64* inverse) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	geometry_key(&key, "subsurface", "", index);
	struct text value = make_text(row_bytes, sizeof(row_bytes));
	put_raw(&value, coordinate, 1);
	put_raw_list(&value, coordinates, 3, 8);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)row_bytes, (i64)value.length, 0);
	write_matrix(index, "+", cells);
	write_matrix(index, "-", inverse);
}

static void clear_geometry(u64 index) {
	static const char* const signs[2] = { "+", "-" };
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	geometry_key(&key, "subsurface", "", index);
	host_call(CALL_CLEAR, (i64)key_bytes, (i64)key.length, 0, 0, 0);
	for (int row = 0; row < 2; row++) {
		key = make_text(key_bytes, sizeof(key_bytes));
		geometry_key(&key, "matrix", signs[row], index);
		host_call(CALL_CLEAR, (i64)key_bytes, (i64)key.length, 0, 0, 0);
	}
}

static void clear_object(u64 object_class, u64 index) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, object_class, index);
	host_call(CALL_CLEAR, (i64)key_bytes, (i64)key.length, 0, 0, 0);
}

static struct root_row counted_root;
static struct celestial_row counted_celestial;
static struct terrestrial_row counted_terrestrial;
static struct physical_row counted_physical;

/* call_<Class>_Event: raises the object's count of events and gives the count before, which is the number
 * the event carries. 0 when the object is not there. The row is read and written here, so a copy a caller
 * holds of the same object is stale afterwards. */
static int advance(u64 object_class, u64 index, u64* event_count) {
	if (object_class == CLASS_ROOT && read_root(index, &counted_root)) {
		*event_count = counted_root.event_count++;
		write_root(index, &counted_root);
		return 1;
	}
	if (object_class == CLASS_CELESTIAL && read_celestial(index, &counted_celestial)) {
		*event_count = counted_celestial.event_count++;
		write_celestial(index, &counted_celestial);
		return 1;
	}
	if (object_class == CLASS_TERRESTRIAL && read_terrestrial(index, &counted_terrestrial)) {
		*event_count = counted_terrestrial.event_count++;
		write_terrestrial(index, &counted_terrestrial);
		return 1;
	}
	if (object_class == CLASS_PHYSICAL && read_physical(index, &counted_physical)) {
		*event_count = counted_physical.event_count++;
		write_physical(index, &counted_physical);
		return 1;
	}
	return 0;
}

static int object_exists(u64 object_class, i64 index) {
	if (index <= 0) {
		return 0;
	}
	if (object_class == CLASS_ROOT) {
		return read_root((u64)index, &counted_root);
	}
	if (object_class == CLASS_CELESTIAL) {
		return read_celestial((u64)index, &counted_celestial);
	}
	if (object_class == CLASS_TERRESTRIAL) {
		return read_terrestrial((u64)index, &counted_terrestrial);
	}
	return object_class == CLASS_PHYSICAL && read_physical((u64)index, &counted_physical);
}

/* ---- children ---------------------------------------------------------------------------------------- */

/* Objects a walk has still to look at. Every walk of an action keeps its own here: it uses the places above those
 * taken when it began, and leaves the count as it found it. An object costs its walk at least one call, and a run
 * has 200000 of those (map_host.h), so the calls run out before the places do. */
enum { MAXIMUM_WAITING = 200000, CHILDREN_PAGE = 1000 };

static u64 waiting[MAXIMUM_WAITING];
static u64 waiting_count;

/* How far each waiting object is below the one its walk began at, which is at level 0. */
static u16 waiting_level[MAXIMUM_WAITING];
static u16 level_listed; /* the level of the objects put on `waiting` next */

/* The stock database gathers what a close deletes with a recursive query for each class, and stops one after 1000
 * rounds: an object 1000 levels below where its class's gathering began refuses the call (design/stock/measured.md). */
#ifdef MAP_GUEST_PLANT_UNCOUNTED_LEVELS
/* The planted build: no tree is too deep. */
enum { CLOSE_LEVELS = 0xFFFF };
#else
enum { CLOSE_LEVELS = 1000 };
#endif
static char cursor_row[1024];

/* A read is a journey to the storage, and a transaction lasts five seconds: thousands of objects can be read in it
 * only when they are asked for many at a time. The mark is on a waiting object that has been asked for. */
enum { EXPECTED_AT_ONCE = 128 };
static const u64 EXPECTED = (u64)1 << 63;

static void child_bounds(struct text* begin, struct text* end, u64 parent_class, u64 parent_index, u64 child_class) {
	child_prefix(begin, parent_class, parent_index, child_class);
	child_prefix(end, parent_class, parent_index, child_class);
	put_bytes(end, "\xff", 1);
}

static void expect_children(u64 parent_class, u64 parent_index, u64 child_class) {
	char begin_bytes[128];
	char end_bytes[128];
	struct text begin = make_text(begin_bytes, sizeof(begin_bytes));
	struct text end = make_text(end_bytes, sizeof(end_bytes));
	child_bounds(&begin, &end, parent_class, parent_index, child_class);
	host_call(CALL_EXPECT, (i64)begin_bytes, (i64)begin.length, (i64)end_bytes, (i64)end.length, CHILDREN_PAGE);
}

/* An object's row and its first page of children, of one class or, with `second_class` not 0, of two. */
static void expect_object(u64 object_class, u64 index, u64 first_class, u64 second_class) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, object_class, index);
	host_call(CALL_EXPECT, (i64)key_bytes, (i64)key.length, (i64)key_bytes, 0, 0);
	expect_children(object_class, index, first_class);
	if (second_class != 0) {
		expect_children(object_class, index, second_class);
	}
}

/* The object that waits on top, taken off. When it has not been asked for, it and those next under it are. */
static u64 take_waiting(u64 below, u64 object_class, u64 first_class, u64 second_class) {
	for (u64 place = waiting_count;
	     place > below && waiting_count - place < EXPECTED_AT_ONCE && (waiting[place - 1] & EXPECTED) == 0;
	     place--) {
		expect_object(object_class, waiting[place - 1], first_class, second_class);
		waiting[place - 1] |= EXPECTED;
	}
	return waiting[--waiting_count] & ~EXPECTED;
}

/* The same for objects shown in order: at every EXPECTED_AT_ONCE after `first`, the next are asked for. */
static void expect_shown(u64 first, u64 place, u64 object_class, u64 first_class, u64 second_class) {
	if ((place - first) % EXPECTED_AT_ONCE != 0) {
		return;
	}
	for (u64 next = place; next < waiting_count && next - place < EXPECTED_AT_ONCE; next++) {
		expect_object(object_class, waiting[next], first_class, second_class);
	}
}

static void wait_for(u64 index) {
	if (waiting_count >= MAXIMUM_WAITING) {
		action_failed = 1;
		return;
	}
	waiting_level[waiting_count] = level_listed;
	waiting[waiting_count++] = index;
}

/* The number of children of one class, however many: they are read a page at a time. With `kept`, each is also put
 * on `waiting`, in index order. The key's last element is the child's index in twenty digits, sitting just before
 * the element's closing zero. */
static u64 walk_children(u64 parent_class, u64 parent_index, u64 child_class, int kept) {
	char begin_bytes[128];
	char end_bytes[128];
	struct text begin = make_text(begin_bytes, sizeof(begin_bytes));
	struct text end = make_text(end_bytes, sizeof(end_bytes));
	child_bounds(&begin, &end, parent_class, parent_index, child_class);
	u64 found = 0;
	for (;;) {
		i64 rows =
		    host_call(CALL_RANGE, (i64)begin_bytes, (i64)begin.length, (i64)end_bytes, (i64)end.length, CHILDREN_PAGE);
		u64 key_length = 0;
		/* A full page says only that it is full: its rows are taken until there is none. */
		for (i64 row = 0; rows < 0 || row < rows; row++) {
			i64 length = host_call(CALL_NEXT, (i64)cursor_row, sizeof(cursor_row), 0, 0, 0);
			if (length < 0 && rows < 0 && row > 0) {
				break;
			}
			if (length < 4 || length > (i64)sizeof(cursor_row)) {
				action_failed = 1;
				return 0;
			}
			key_length = read_number((const u8*)cursor_row, 4);
			if (key_length < 21 || key_length + 4 > (u64)length || key_length >= sizeof(begin_bytes)) {
				action_failed = 1;
				return 0;
			}
			if (kept) {
				const char* digits = cursor_row + 4 + key_length - 21;
				u64 value = 0;
				for (int digit = 0; digit < 20; digit++) {
					value = value * 10 + (u64)(digits[digit] - '0');
				}
				wait_for(value);
			}
			found++;
		}
#ifdef MAP_GUEST_PLANT_ONE_PAGE
		/* The planted build: a full page is taken for all there is. */
		return found;
#endif
		if (rows >= 0 || action_failed) {
			return found;
		}
		/* On from the key right after the last. */
		begin = make_text(begin_bytes, sizeof(begin_bytes));
		put_bytes(&begin, cursor_row + 4, key_length);
		put_bytes(&begin, "\x00", 1);
	}
}

static u64 list_children(u64 parent_class, u64 parent_index, u64 child_class) {
	return walk_children(parent_class, parent_index, child_class, 1);
}

static u64 count_children(u64 parent_class, u64 parent_index, u64 child_class) {
	return walk_children(parent_class, parent_index, child_class, 0);
}

static void write_child(int present, u64 parent_class, u64 parent_index, u64 child_class, u64 child_index) {
	char key_bytes[128];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	child_prefix(&key, parent_class, parent_index, child_class);
	put_number_element(&key, child_index, 20);
	host_call(present ? CALL_SET : CALL_CLEAR, (i64)key_bytes, (i64)key.length, (i64)key_bytes, 0, 0);
}

/* The facts the rules read about an object that has a parent, written or cleared with its row in the one
 * transaction. */
static void write_object_facts(int present,
                               u64 object_class,
                               u64 index,
                               u64 parent_class,
                               u64 parent_index,
                               u64 type,
                               u64 subtype) {
	char own_name[32];
	char parent_name[32];
	u64 own_length = object_name(own_name, object_class, index);
	u64 parent_length = object_name(parent_name, parent_class, parent_index);
	write_number_fact(present, "msf_class", own_name, own_length, object_class);
	write_fact(present, "msf_parent", own_name, own_length, parent_name, parent_length);
	write_number_fact(present, "msf_type", own_name, own_length, type);
	write_number_fact(present, "msf_subtype", own_name, own_length, subtype);
}

static void write_physical_facts(int present, u64 index, const struct physical_row* row) {
	write_object_facts(present, CLASS_PHYSICAL, index, row->parent_class, row->parent_index, row->type, row->subtype);
}

/* ---- asking the rules --------------------------------------------------------------------------------- */

static void put_bound(struct text* pattern, const char* bytes, u64 count) {
	put_bytes(pattern, "\x01", 1);
	put_raw(pattern, count, 2);
	put_bytes(pattern, bytes, count);
}

static void put_predicate(struct text* pattern, const char* predicate, u64 arguments) {
	u64 length = length_of(predicate);
	put_raw(pattern, length, 1);
	put_bytes(pattern, predicate, length);
	put_raw(pattern, arguments, 1);
}

/* 1 when the rules say the persona may write, 0 when they do not. An incomplete search fails the action. */
static int may_write(i64 persona) {
#ifdef MAP_GUEST_PLANT_NO_RIGHTS
	/* The planted build: the rules are not asked. */
	(void)persona;
	return 1;
#else
	char pattern_bytes[128];
	char digits[24];
	struct text number = make_text(digits, sizeof(digits));
	put_padded(&number, (u64)persona, 20);
	struct text pattern = make_text(pattern_bytes, sizeof(pattern_bytes));
	put_predicate(&pattern, "msf_may_write", 2);
	put_bound(&pattern, digits, number.length);
	put_bytes(&pattern, "\x00", 1);
	i64 answers = host_call(CALL_QUERY, (i64)pattern_bytes, (i64)pattern.length, 0, 0, 0);
	if (answers < 0) {
		action_failed = 1;
		return 0;
	}
	return answers > 0;
#endif
}

static char violation_messages[8][160];

/* No type and no subtype is this large. A value that is NULL is asked of the rules as this, so it breaks no rule
 * that compares it and still answers to a rule that reads the parent alone. */
enum { TYPE_NOT_GIVEN = 999 };

/* Adds an error for each type rule the proposed child would break under this parent. The message is the
 * rule's own: the last column of each answer. No rule speaks of an object under a root or of a physical object
 * under another, so there this adds nothing. */
static void add_type_violations(u64 parent_class, u64 parent_index, u64 child_class, u64 type, u64 subtype) {
	char pattern_bytes[256];
	char name[32];
	char digits[8];
	struct text pattern = make_text(pattern_bytes, sizeof(pattern_bytes));
	put_predicate(&pattern, "msf_type_violation", 6);
	struct text number = make_text(digits, sizeof(digits));
	put_padded(&number, parent_class, 3);
	put_bound(&pattern, digits, 3);
	u64 name_length = object_name(name, parent_class, parent_index);
	put_bound(&pattern, name, name_length);
	number = make_text(digits, sizeof(digits));
	put_padded(&number, child_class, 3);
	put_bound(&pattern, digits, 3);
	number = make_text(digits, sizeof(digits));
	put_padded(&number, type, 3);
	put_bound(&pattern, digits, 3);
	number = make_text(digits, sizeof(digits));
	put_padded(&number, subtype, 3);
	put_bound(&pattern, digits, 3);
	put_bytes(&pattern, "\x00", 1);
	i64 answers = host_call(CALL_QUERY, (i64)pattern_bytes, (i64)pattern.length, 0, 0, 0);
	if (answers < 0 || answers > 8) {
		action_failed = 1;
		return;
	}
	for (i64 index = 0; index < answers; index++) {
		i64 length = host_call(CALL_NEXT, (i64)cursor_row, sizeof(cursor_row), 0, 0, 0);
		if (length < 0 || length > (i64)sizeof(cursor_row)) {
			action_failed = 1;
			return;
		}
		/* Six columns, each a u32 length and bytes; the message is the sixth. */
		u64 offset = 0;
		u64 column_length = 0;
		for (int column = 0; column < 6; column++) {
			if (offset + 4 > (u64)length) {
				action_failed = 1;
				return;
			}
			column_length = read_number((const u8*)cursor_row + offset, 4);
			offset += 4;
			if (column < 5) {
				offset += column_length;
			}
		}
		if (offset + column_length > (u64)length || column_length > sizeof(violation_messages[0])) {
			action_failed = 1;
			return;
		}
		for (u64 byte = 0; byte < column_length; byte++) {
			violation_messages[index][byte] = cursor_row[offset + byte];
		}
		add_error_bytes(21, violation_messages[index], column_length, "");
	}
}

/* ---- object text, as the stock Format_ functions and Json_RMRoot and Json_RMPObject write it --------------- */

static void put_pair(struct text* out, u64 object_class, u64 index) {
	put(out, "{\"wClass\":");
	put_unsigned(out, object_class);
	put(out, ",\"twObjectIx\":");
	put_unsigned(out, index);
	put(out, "}");
}

static void put_object_head(struct text* out,
                            u64 parent_class,
                            u64 parent_index,
                            u64 object_class,
                            u64 index,
                            u64 event_count,
                            u64 flags) {
	put(out, "{\"ObjectHead\":{\"Parent\":");
	put_pair(out, parent_class, parent_index);
	put(out, ",\"Self\":");
	put_pair(out, object_class, index);
	put(out, ",\"twEventIz\":");
	put_unsigned(out, event_count);
	put(out, ",\"wFlags\":");
	put_unsigned(out, flags);
	put(out, "}");
}

static void put_list(struct text* out, const u64* bits, int count) {
	put(out, "[");
	for (int index = 0; index < count; index++) {
		if (index != 0) {
			put(out, ",");
		}
		put_double(out, bits[index]);
	}
	put(out, "]");
}

static void put_type_members(struct text* out, u64 type, u64 subtype, u64 fiction, u64 movable) {
	put(out, "\"bType\":");
	put_unsigned(out, type);
	put(out, ",\"bSubtype\":");
	put_unsigned(out, subtype);
	put(out, ",\"bFiction\":");
	put_unsigned(out, fiction);
	put(out, ",\"bMovable\":");
	put_unsigned(out, movable);
}

static void put_transform_members(struct text* out, const u64* transform) {
	put(out, "\"dp3Position\":");
	put_list(out, &transform[0], 3);
	put(out, ",\"dq4Rotation\":");
	put_list(out, &transform[3], 4);
	put(out, ",\"dd3Scale\":");
	put_list(out, &transform[7], 3);
}

/* The byte offset of the character `wanted` characters into `bytes`. */
static u64 character_offset(const char* bytes, u64 length, u64 wanted) {
	u64 offset = 0;
	u64 characters = 0;
	while (offset < length) {
		if (((u8)bytes[offset] & 0xC0) != 0x80) {
			if (characters == wanted) {
				return offset;
			}
			characters++;
		}
		offset++;
	}
	return length;
}

/* The resource name as sent. `~<prefix>:<ten characters>` is sent as a sector's address; the stored name stays
 * as it was given. */
static void put_resource_name(struct text* out, const char* name, u64 length) {
	u64 colon = 0;
	while (colon < length && name[colon] != ':') {
		colon++;
	}
	if (length == 0 || name[0] != '~' || colon == length ||
	    count_characters(name + colon + 1, length - colon - 1) != 10) {
		put_string(out, name, length);
		return;
	}
	const char* sector = name + colon + 1;
	u64 sector_length = length - colon - 1;
	u64 first = character_offset(sector, sector_length, 1);
	u64 fourth = character_offset(sector, sector_length, 4);
	u64 seventh = character_offset(sector, sector_length, 7);
	put(out, "\"https://");
	put_inside_string(out, name + 1, colon - 1);
	put(out, "-cdn.rp1.com/sector/");
	put_inside_string(out, sector, first);
	put(out, "/");
	put_inside_string(out, sector + first, fourth - first);
	put(out, "/");
	put_inside_string(out, sector + fourth, seventh - fourth);
	put(out, "/");
	put_inside_string(out, sector, sector_length);
	put(out, ".json\"");
}

/* An attachment point sends its reference alone; anything else sends a Resource. */
static void put_resource_members(struct text* out,
                                 u64 subtype,
                                 i64 resource,
                                 const char* name,
                                 u64 name_length,
                                 const char* reference,
                                 u64 reference_length) {
	if (subtype == SUBTYPE_ATTACHMENT) {
		put(out, "\"sAttachment\":");
		put_string(out, reference, reference_length);
		return;
	}
	put(out, "\"Resource\":{\"qwResource\":");
	put_signed(out, resource);
	put(out, ",\"sName\":");
	put_resource_name(out, name, name_length);
	put(out, ",\"sReference\":");
	put_string(out, reference, reference_length);
	put(out, "}");
}

/* A physical object's fields with no head and no child count: what an open event carries. */
static void put_physical_members(struct text* out, const struct physical_row* row) {
	put_type_members(out, row->type, row->subtype, row->fiction, row->movable);
	put(out, ",\"wsName\":");
	put_string(out, row->name, row->name_length);
	put(out, ",");
	put_transform_members(out, row->transform);
	put(out, ",\"dd3Bound\":");
	put_list(out, row->bound, 3);
	put(out, ",");
	put_resource_members(out,
	                     row->subtype,
	                     row->resource,
	                     row->resource_name,
	                     row->resource_name_length,
	                     row->reference,
	                     row->reference_length);
}

static char object_text[8192];

static u64 physical_text(u64 index, const struct physical_row* row, u64 flags, u64 children) {
	struct text out = make_text(object_text, sizeof(object_text));
	put_object_head(&out, row->parent_class, row->parent_index, CLASS_PHYSICAL, index, row->event_count, flags);
	put(&out, ",");
	put_physical_members(&out, row);
	put(&out, ",\"nChildren\":");
	put_unsigned(&out, children);
	put(&out, "}");
	if (out.overflowed) {
		action_failed = 1;
	}
	return out.length;
}

static u64 root_text(u64 index, const struct root_row* row, u64 flags) {
	struct text out = make_text(object_text, sizeof(object_text));
	put_object_head(&out, row->parent_class, row->parent_index, CLASS_ROOT, index, row->event_count, flags);
	put(&out, ",\"wsName\":");
	put_string(&out, row->name, row->name_length);
	put(&out, "}");
	if (out.overflowed) {
		action_failed = 1;
	}
	return out.length;
}

/* ---- a celestial object's text, as Json_RMCObject and Format_Placement_C write it ---------------------------- */

static int is_body_type(u64 type) {
	return type == CELESTIAL_STAR || type == CELESTIAL_PLANET || type == CELESTIAL_MOON || type == CELESTIAL_DEBRIS ||
	       type == CELESTIAL_SATELLITE;
}

static int is_ring(const struct celestial_row* row) {
	return row->type == CELESTIAL_DEBRIS && row->subtype == CELESTIAL_SUBTYPE_RING;
}

/* The row holds an orbit: its brightness and reflectivity are then the orbit's axis. */
static int in_orbit(const struct celestial_row* row) {
	return row->period != 0 && is_positive(row->orbit_spin[0]) && is_positive(row->orbit_spin[1]);
}

/* The third number of an orbit's axis, a unit vector: the square root of one less the squares of the other two,
 * in that order, and zero where that is negative or a step is not finite. */
static u64 orbit_axis_z(u64 axis_x, u64 axis_y) {
	int refused_before = number_refused;
	number_refused = 0;
	u64 x_squared = multiply(axis_x, axis_x);
	u64 y_squared = multiply(axis_y, axis_y);
	u64 remainder = subtract(subtract(DOUBLE_ONE, x_squared), y_squared);
	u64 third = DOUBLE_ZERO;
	if (!number_refused && !is_negative(remainder)) {
		third = square_root(remainder);
	}
	if (number_refused) {
		third = DOUBLE_ZERO;
	}
	number_refused = refused_before;
	return third;
}

/* Whether two numbers reach past the unit circle. Sets `number_refused` when a square is not finite. */
static int axis_outside(u64 axis_x, u64 axis_y) {
	u64 x_squared = multiply(axis_x, axis_x);
	u64 y_squared = multiply(axis_y, axis_y);
	u64 sum = add(x_squared, y_squared);
	return !number_refused && is_greater(sum, DOUBLE_ONE);
}

/* A single as a client reads it from the stock database's text of it: the host works the text out. */
static void put_single(struct text* out, u64 bits) {
	u8 sent[8];
	if (host_call(CALL_SINGLE_SENT, (i64)bits, (i64)sent, 0, 0, 0) != 0) {
		out->overflowed = 1;
		return;
	}
	put_double(out, read_number(sent, 8));
}

/* The placement as its form reads it: an orbit alone, or a spin with a position, a ring, a body's precession or
 * a position, each followed by the brightness and the reflectivity that are not negative. A row that fits no
 * form is read by its type. An orbit's axis is two singles sent as the doubles they widen to. */
static void put_placement_members(struct text* out, const struct celestial_row* row) {
	u64 brightness = row->properties[PROPERTY_BRIGHTNESS];
	u64 reflectivity = row->properties[PROPERTY_REFLECTIVITY];
	if (in_orbit(row)) {
		put(out, "\"Orbit\":{\"dttxPeriod\":");
		put_signed(out, row->period);
		put(out, ",\"dttxOrigin\":");
		put_signed(out, row->origin);
		put(out, ",\"dA\":");
		put_double(out, row->orbit_spin[0]);
		put(out, ",\"dB\":");
		put_double(out, row->orbit_spin[1]);
		put(out, ",\"d3Precession\":");
		put_list(out, &row->transform[0], 3);
		put(out, ",\"dv3Axis\":[");
		put_double(out, brightness);
		put(out, ",");
		put_double(out, reflectivity);
		put(out, ",");
		put_double(out, orbit_axis_z(brightness, reflectivity));
		put(out, "]}");
		return;
	}
	if (row->period != 0 && is_zero(row->orbit_spin[0]) && is_zero(row->orbit_spin[1])) {
		put(out, "\"Spin\":{\"dttxPeriod\":");
		put_signed(out, row->period);
		put(out, ",\"dttxOrigin\":");
		put_signed(out, row->origin);
		put(out, "},\"dp3Position\":");
		put_list(out, &row->transform[0], 3);
	} else if (row->period == 0 && is_positive(row->orbit_spin[0]) && is_positive(row->orbit_spin[1])) {
		/* A ring's outer radius is kept where an orbit's first semi-axis is, and its inner where the second is. */
		put(out, "\"Ring\":{\"dInner\":");
		put_double(out, row->orbit_spin[1]);
		put(out, ",\"dOuter\":");
		put_double(out, row->orbit_spin[0]);
		put(out, "}");
	} else {
		put(out, is_body_type(row->type) ? "\"dv3Precession\":" : "\"dp3Position\":");
		put_list(out, &row->transform[0], 3);
	}
	if (!is_negative(brightness)) {
		put(out, ",\"fBrightness\":");
		put_single(out, brightness);
	}
	if (!is_negative(reflectivity)) {
		put(out, ",\"fReflectivity\":");
		put_single(out, reflectivity);
	}
}

/* The mass, the gravity and the colour. A star's colour column is its temperature, sent whole; any other
 * object's is 0xRRGGBB, sent as six upper-case hexadecimal digits of its low 24 bits. */
static void put_property_members(struct text* out, const struct celestial_row* row) {
	static const char hex[] = "0123456789ABCDEF";
	i64 whole = 0;
	put(out, "\"fMass\":");
	put_single(out, row->properties[PROPERTY_MASS]);
	put(out, ",\"fGravity\":");
	put_single(out, row->properties[PROPERTY_GRAVITY]);
	if (!round_half_even(row->properties[PROPERTY_COLOR], &whole)) {
		out->overflowed = 1;
		return;
	}
	if (row->type == CELESTIAL_STAR) {
		put(out, ",\"fTemperature\":");
		put_signed(out, whole);
		return;
	}
	put(out, ",\"rgbColor\":\"");
	for (int place = 5; place >= 0; place--) {
		put_bytes(out, &hex[((u64)whole >> (4 * place)) & 15], 1);
	}
	put(out, "\"");
}

static void put_placed_type_members(struct text* out, u64 type, u64 subtype, u64 fiction) {
	put(out, "\"bType\":");
	put_unsigned(out, type);
	put(out, ",\"bSubtype\":");
	put_unsigned(out, subtype);
	put(out, ",\"bFiction\":");
	put_unsigned(out, fiction);
}

/* A celestial object's fields with no head and no child count: what an open event carries. */
static void put_celestial_members(struct text* out, const struct celestial_row* row) {
	put_placed_type_members(out, row->type, row->subtype, row->fiction);
	put(out, ",\"wsName\":");
	put_string(out, row->name, row->name_length);
	put(out, ",");
	put_placement_members(out, row);
	put(out, ",\"dq4Rotation\":");
	put_list(out, &row->transform[3], 4);
	put(out, ",\"dd3Scale\":");
	put_list(out, &row->transform[7], 3);
	put(out, ",\"dd3Bound\":");
	put_list(out, row->bound, 3);
	put(out, ",");
	put_resource_members(out,
	                     row->subtype,
	                     row->resource,
	                     row->resource_name,
	                     row->resource_name_length,
	                     row->reference,
	                     row->reference_length);
	put(out, ",");
	put_property_members(out, row);
}

static u64 celestial_text(u64 index, const struct celestial_row* row, u64 flags, u64 children) {
	struct text out = make_text(object_text, sizeof(object_text));
	put_object_head(&out, row->parent_class, row->parent_index, CLASS_CELESTIAL, index, row->event_count, flags);
	put(&out, ",");
	put_celestial_members(&out, row);
	put(&out, ",\"nChildren\":");
	put_unsigned(&out, children);
	put(&out, "}");
	if (out.overflowed) {
		action_failed = 1;
	}
	return out.length;
}

/* A terrestrial object's fields with no head and no child count. */
static void put_terrestrial_members(struct text* out, const struct terrestrial_row* row) {
	put_placed_type_members(out, row->type, row->subtype, row->fiction);
	put(out, ",\"wsName\":");
	put_string(out, row->name, row->name_length);
	put(out, ",");
	put_transform_members(out, row->transform);
	put(out, ",\"dd3Bound\":");
	put_list(out, row->bound, 3);
	put(out, ",");
	put_resource_members(out,
	                     row->subtype,
	                     row->resource,
	                     row->resource_name,
	                     row->resource_name_length,
	                     row->reference,
	                     row->reference_length);
	put(out, ",\"bLockToGround\":");
	put_unsigned(out, row->properties[0]);
	put(out, ",\"bYouth\":");
	put_unsigned(out, row->properties[1]);
	put(out, ",\"bAdult\":");
	put_unsigned(out, row->properties[2]);
	put(out, ",\"bAvatar\":");
	put_unsigned(out, row->properties[3]);
}

static u64 terrestrial_text(u64 index, const struct terrestrial_row* row, u64 flags, u64 children) {
	struct text out = make_text(object_text, sizeof(object_text));
	put_object_head(&out, row->parent_class, row->parent_index, CLASS_TERRESTRIAL, index, row->event_count, flags);
	put(&out, ",");
	put_terrestrial_members(&out, row);
	put(&out, ",\"nChildren\":");
	put_unsigned(&out, children);
	put(&out, "}");
	if (out.overflowed) {
		action_failed = 1;
	}
	return out.length;
}

/* ---- the answer ---------------------------------------------------------------------------------------- */

static char body_bytes[3 * 1024 * 1024];
static struct text body = { body_bytes, sizeof(body_bytes), 0, 0 };
static int record_sets;
static int rows_in_set;

static void open_record_set(void) {
	put(&body, record_sets++ == 0 ? "[" : ",[");
	rows_in_set = 0;
}

static void close_record_set(void) {
	put(&body, "]");
}

/* A row holding one object's text: {"Object":"<the text, as a JSON string>"}. */
static void add_object_row(u64 length) {
	put(&body, rows_in_set++ == 0 ? "{\"Object\":" : ",{\"Object\":");
	put_string(&body, object_text, length);
	put(&body, "}");
}

/* A record set of the physical children of an object, each as a child is shown: partial, with its own count
 * of children. */
static void add_physical_children(u64 parent_class, u64 parent_index) {
	u64 first = waiting_count;
	list_children(parent_class, parent_index, CLASS_PHYSICAL);
	open_record_set();
	for (u64 child = first; child < waiting_count && !action_failed; child++) {
		static struct physical_row row;
		expect_shown(first, child, CLASS_PHYSICAL, CLASS_PHYSICAL, 0);
		if (!read_physical(waiting[child], &row)) {
			action_failed = 1;
			return;
		}
		u64 grandchildren = count_children(CLASS_PHYSICAL, waiting[child], CLASS_PHYSICAL);
		add_object_row(physical_text(waiting[child], &row, FLAG_PARTIAL, grandchildren));
	}
	close_record_set();
	waiting_count = first;
}

/* A celestial object's count of children is of its celestial and its terrestrial children both, whatever its
 * type. */
static u64 count_celestial_children(u64 index) {
	u64 count = count_children(CLASS_CELESTIAL, index, CLASS_CELESTIAL);
	return count + count_children(CLASS_CELESTIAL, index, CLASS_TERRESTRIAL);
}

/* A terrestrial object's children are terrestrial and physical objects. */
static u64 count_terrestrial_children(u64 index) {
	u64 count = count_children(CLASS_TERRESTRIAL, index, CLASS_TERRESTRIAL);
	return count + count_children(CLASS_TERRESTRIAL, index, CLASS_PHYSICAL);
}

/* A record set of the celestial children of an object, each partial, with its own count of children. */
static void add_celestial_children(u64 parent_class, u64 parent_index) {
	u64 first = waiting_count;
	list_children(parent_class, parent_index, CLASS_CELESTIAL);
	open_record_set();
	for (u64 child = first; child < waiting_count && !action_failed; child++) {
		static struct celestial_row row;
		expect_shown(first, child, CLASS_CELESTIAL, CLASS_CELESTIAL, CLASS_TERRESTRIAL);
		if (!read_celestial(waiting[child], &row)) {
			action_failed = 1;
			return;
		}
		add_object_row(celestial_text(waiting[child], &row, FLAG_PARTIAL, count_celestial_children(waiting[child])));
	}
	close_record_set();
	waiting_count = first;
}

/* A record set of the terrestrial children of an object, in the same way. */
static void add_terrestrial_children(u64 parent_class, u64 parent_index) {
	u64 first = waiting_count;
	list_children(parent_class, parent_index, CLASS_TERRESTRIAL);
	open_record_set();
	for (u64 child = first; child < waiting_count && !action_failed; child++) {
		static struct terrestrial_row row;
		expect_shown(first, child, CLASS_TERRESTRIAL, CLASS_TERRESTRIAL, CLASS_PHYSICAL);
		if (!read_terrestrial(waiting[child], &row)) {
			action_failed = 1;
			return;
		}
		add_object_row(
		    terrestrial_text(waiting[child], &row, FLAG_PARTIAL, count_terrestrial_children(waiting[child])));
	}
	close_record_set();
	waiting_count = first;
}

/* A row of named columns is opened here; the caller writes the columns and the closing brace. */
static void open_column_row(void) {
	put(&body, rows_in_set++ == 0 ? "{" : ",{");
}

/* ---- events -------------------------------------------------------------------------------------------- */

static char event_bytes[8192];

/* An event as far as the opening of pObject. The caller writes pObject's members, then calls event_child,
 * writes pChild's members, and calls push_event. */
static struct text begin_event(const char* type,
                               u64 object_class,
                               u64 index,
                               u64 child_class,
                               u64 child_index,
                               u64 flags,
                               u64 event_count) {
	struct text event = make_text(event_bytes, sizeof(event_bytes));
	put(&event, "{\"sType\":\"");
	put(&event, type);
	put(&event, "\",\"pControl\":{\"Self\":");
	put_pair(&event, object_class, index);
	put(&event, ",\"Child\":");
	put_pair(&event, child_class, child_index);
	put(&event, ",\"wFlags\":");
	put_unsigned(&event, flags);
	put(&event, ",\"twEventIz\":");
	put_unsigned(&event, event_count);
	put(&event, "},\"pObject\":{");
	return event;
}

static void event_child(struct text* event) {
	put(event, "},\"pChild\":{");
}

/* Appends the event to the map's log. The host gives it its place: the commit's, and within the commit the
 * order events were made in. */
static void push_event(struct text* event) {
	put(event, "},\"pChange\":{}}");
	if (event->overflowed) {
		action_failed = 1;
		return;
	}
	host_call(CALL_EVENT, (i64)event->bytes, (i64)event->length, 0, 0, 0);
}

/* A change to one object's own fields: on the object, no child. */
static struct text begin_change_event(const char* type, u64 object_class, u64 index, u64 event_count) {
	return begin_event(type, object_class, index, 0, 0, FLAG_PARTIAL, event_count);
}

static void push_change_event(struct text* event) {
	event_child(event);
	push_event(event);
}

/* ---- the checks the procedures share ------------------------------------------------------------------------ */

/* call_<Class>_Validate: the first of four checks that fails, and 1 when one did. */
static int writer_refused(u64 object_class, i64 index, const char* parameter) {
	if (request_persona <= 0) {
		add_error(1, "twRPersonaIx", " is invalid");
	} else if (index <= 0) {
		add_error(2, parameter, " is invalid");
	} else if (!object_exists(object_class, index)) {
		add_error(3, parameter, " is unknown");
	} else if (!may_write(request_persona)) {
		add_error(4, "Invalid rights", "");
	}
	return error_count != 0 || action_failed;
}

/* The two checks of a read. Both can fail; nobody, persona 0, may read. */
static int reader_refused(i64 index, const char* noun) {
	if (request_persona < 0) {
		add_error(1, "Session", " is invalid");
	}
	if (index <= 0) {
		add_error(2, noun, " is invalid");
	}
	return error_count != 0;
}

static const struct parameter TYPE_PARAMETERS[4] = { { "Type_bType", KIND_TINY_INTEGER, 0 },
	                                                 { "Type_bSubtype", KIND_TINY_INTEGER, 0 },
	                                                 { "Type_bFiction", KIND_TINY_INTEGER, 0 },
	                                                 { "Type_bMovable", KIND_TINY_INTEGER, 0 } };
static const struct parameter RESOURCE_PARAMETERS[3] = { { "Resource_qwResource", KIND_BIG_INTEGER, 0 },
	                                                     { "Resource_sName", KIND_TEXT, 48 },
	                                                     { "Resource_sReference", KIND_TEXT, 128 } };
static const struct parameter TRANSFORM_PARAMETERS[10] = {
	{ "Transform_Position_dX", KIND_DOUBLE, 0 }, { "Transform_Position_dY", KIND_DOUBLE, 0 },
	{ "Transform_Position_dZ", KIND_DOUBLE, 0 }, { "Transform_Rotation_dX", KIND_DOUBLE, 0 },
	{ "Transform_Rotation_dY", KIND_DOUBLE, 0 }, { "Transform_Rotation_dZ", KIND_DOUBLE, 0 },
	{ "Transform_Rotation_dW", KIND_DOUBLE, 0 }, { "Transform_Scale_dX", KIND_DOUBLE, 0 },
	{ "Transform_Scale_dY", KIND_DOUBLE, 0 },    { "Transform_Scale_dZ", KIND_DOUBLE, 0 }
};
static const struct parameter BOUND_PARAMETERS[3] = { { "Bound_dX", KIND_DOUBLE, 0 },
	                                                  { "Bound_dY", KIND_DOUBLE, 0 },
	                                                  { "Bound_dZ", KIND_DOUBLE, 0 } };
static const struct parameter NAME_PARAMETER = { "Name_wsRMPObjectId", KIND_TEXT, 48 };
static const struct parameter OWNER_PARAMETER = { "Owner_twRPersonaIx", KIND_BIG_INTEGER, 0 };
static const struct parameter ROOT_INDEX_PARAMETER = { "twRMRootIx", KIND_BIG_INTEGER, 0 };
static const struct parameter PHYSICAL_INDEX_PARAMETER = { "twRMPObjectIx", KIND_BIG_INTEGER, 0 };

/* The attribute validators. Every error is number 21, and every one that fails is reported. */

static void check_flag(const struct value* flag, const char* parameter) {
	if (flag->is_null) {
		add_error(21, parameter, " is NULL");
	} else if (flag->integer != 0 && flag->integer != 1) {
		add_error(21, parameter, " is invalid");
	}
}

/* `stored_subtype` is the object's own subtype, and -1 for an object being opened. */
static void check_type(const struct value* type, i64 stored_subtype, u64 parent_class, u64 parent_index) {
	if (type[0].is_null) {
		add_error(21, "Type_bType", " is NULL");
	}
	if (type[1].is_null) {
		add_error(21, "Type_bSubtype", " is NULL");
	} else if (stored_subtype >= 0 &&
	           (type[1].integer == SUBTYPE_ATTACHMENT) != (stored_subtype == SUBTYPE_ATTACHMENT)) {
		add_error(21, "Type_bSubtype", " can't change to or from 255");
	}
	check_flag(&type[2], "Type_bFiction");
	check_flag(&type[3], "Type_bMovable");
	add_type_violations(parent_class,
	                    parent_index,
	                    CLASS_PHYSICAL,
	                    type[0].is_null ? TYPE_NOT_GIVEN : (u64)type[0].integer,
	                    type[1].is_null ? TYPE_NOT_GIVEN : (u64)type[1].integer);
}

static void check_owner(const struct value* owner) {
	if (owner->is_null) {
		add_error(21, "Owner_twRPersonaIx", " is NULL");
	} else if (owner->integer < 1 || owner->integer > 0x0000FFFFFFFFFFFC) {
		add_error(21, "Owner_twRPersonaIx", " is invalid");
	}
}

static void check_resource(const struct value* resource) {
	for (int part = 0; part < 3; part++) {
		if (resource[part].is_null) {
			add_error(21, RESOURCE_PARAMETERS[part].name, " is NULL");
		}
	}
}

static void check_transform(const struct value* transform) {
	for (int part = 0; part < 10; part++) {
		if (transform[part].is_null) {
			add_error(21, TRANSFORM_PARAMETERS[part].name, " is NULL or NaN");
		}
	}
}

static void check_bound(const struct value* bound) {
	for (int part = 0; part < 3; part++) {
		if (bound[part].is_null) {
			add_error(21, BOUND_PARAMETERS[part].name, " is NULL or NaN");
		} else if (is_negative(bound[part].bits)) {
			add_error(21, BOUND_PARAMETERS[part].name, " is invalid");
		}
	}
}

/* A text column takes its value: a null is the empty text. */
static u64 store_text(char* column, const struct value* value) {
	memcpy(column, value->text, value->text_length);
	return value->text_length;
}

static void store_type(struct physical_row* row, const struct value* type) {
	row->type = (u64)type[0].integer;
	row->subtype = (u64)type[1].integer;
	row->fiction = (u64)type[2].integer;
	row->movable = (u64)type[3].integer;
}

static void store_resource(struct physical_row* row, const struct value* resource) {
	row->resource = resource[0].integer;
	row->resource_name_length = store_text(row->resource_name, &resource[1]);
	row->reference_length = store_text(row->reference, &resource[2]);
}

static void store_transform(struct physical_row* row, const struct value* transform) {
	for (int part = 0; part < 10; part++) {
		row->transform[part] = transform[part].bits;
	}
}

static void store_bound(struct physical_row* row, const struct value* bound) {
	for (int part = 0; part < 3; part++) {
		row->bound[part] = bound[part].bits;
	}
}

/* ---- reads --------------------------------------------------------------------------------------------- */

/* get_RMRoot_Update: the root, then its celestial, terrestrial and physical children. */
static void root_update(void) {
	struct value index;
	convert_all(&ROOT_INDEX_PARAMETER, 1, &index);
	if (request_unusable || reader_refused(index.integer, "Root")) {
		return;
	}
	static struct root_row root;
	if (!read_root((u64)index.integer, &root)) {
		add_error(3, "Root", " does not exist");
		return;
	}
	open_record_set();
	add_object_row(root_text((u64)index.integer, &root, FLAG_FULL));
	close_record_set();
	add_celestial_children(CLASS_ROOT, (u64)index.integer);
	add_terrestrial_children(CLASS_ROOT, (u64)index.integer);
	add_physical_children(CLASS_ROOT, (u64)index.integer);
}

static const struct parameter CELESTIAL_INDEX_PARAMETER = { "twRMCObjectIx", KIND_BIG_INTEGER, 0 };

/* get_RMCObject_Update: the object, then its children in index order. A surface lists its terrestrial children
 * and nothing else does; any other object lists its celestial children. */
static void celestial_update(void) {
	struct value index;
	convert_all(&CELESTIAL_INDEX_PARAMETER, 1, &index);
	if (request_unusable || reader_refused(index.integer, "CObject")) {
		return;
	}
	static struct celestial_row object;
	if (!read_celestial((u64)index.integer, &object)) {
		add_error(3, "CObject", " does not exist");
		return;
	}
	u64 count = count_celestial_children((u64)index.integer);
	open_record_set();
	add_object_row(celestial_text((u64)index.integer, &object, FLAG_FULL, count));
	close_record_set();
	if (object.type == CELESTIAL_SURFACE) {
		add_terrestrial_children(CLASS_CELESTIAL, (u64)index.integer);
	} else {
		add_celestial_children(CLASS_CELESTIAL, (u64)index.integer);
	}
}

/* get_RMPObject_Update: the object, then its physical children in index order. */
static void physical_update(void) {
	struct value index;
	convert_all(&PHYSICAL_INDEX_PARAMETER, 1, &index);
	if (request_unusable || reader_refused(index.integer, "PObject")) {
		return;
	}
	static struct physical_row object;
	if (!read_physical((u64)index.integer, &object)) {
		add_error(3, "PObject", " does not exist");
		return;
	}
	u64 count = count_children(CLASS_PHYSICAL, (u64)index.integer, CLASS_PHYSICAL);
	open_record_set();
	add_object_row(physical_text((u64)index.integer, &object, FLAG_FULL, count));
	close_record_set();
	add_physical_children(CLASS_PHYSICAL, (u64)index.integer);
}

static const struct parameter TERRESTRIAL_INDEX_PARAMETER = { "twRMTObjectIx", KIND_BIG_INTEGER, 0 };

/* get_RMTObject_Update: the object, then its children in index order. A parcel lists its physical children and
 * nothing else does; any other object lists its terrestrial children. */
static void terrestrial_update(void) {
	struct value index;
	convert_all(&TERRESTRIAL_INDEX_PARAMETER, 1, &index);
	if (request_unusable || reader_refused(index.integer, "TObject")) {
		return;
	}
	static struct terrestrial_row object;
	if (!read_terrestrial((u64)index.integer, &object)) {
		add_error(3, "TObject", " does not exist");
		return;
	}
	u64 count = count_terrestrial_children((u64)index.integer);
	open_record_set();
	add_object_row(terrestrial_text((u64)index.integer, &object, FLAG_FULL, count));
	close_record_set();
	if (object.type == TERRESTRIAL_PARCEL) {
		add_physical_children(CLASS_TERRESTRIAL, (u64)index.integer);
	} else {
		add_terrestrial_children(CLASS_TERRESTRIAL, (u64)index.integer);
	}
}

/* ---- search ---------------------------------------------------------------------------------------------- */

enum { MAXIMUM_PATTERN = 64, MAXIMUM_NAME_CHARACTERS = 200, SEARCH_LIMIT = 10 };
enum { PATTERN_ANY_RUN, PATTERN_ANY_ONE, PATTERN_LITERAL };

struct pattern_part {
	u8 kind;
	const char* bytes;
	u64 length;
};

static u64 character_length(const char* bytes, u64 length) {
	u64 count = 1;
	while (count < length && ((u8)bytes[count] & 0xC0) == 0x80) {
		count++;
	}
	return count;
}

static char fold_letter(char letter) {
	return letter >= 'A' && letter <= 'Z' ? (char)(letter - 'A' + 'a') : letter;
}

static int same_letter(const char* left, u64 left_length, const char* right, u64 right_length) {
	if (left_length != right_length) {
		return 0;
	}
	for (u64 index = 0; index < left_length; index++) {
		if (fold_letter(left[index]) != fold_letter(right[index])) {
			return 0;
		}
	}
	return 1;
}

/* The database's LIKE over characters: `%` stands for any run of characters, `_` for any one, and a backslash
 * takes the character after it as itself. Letters from A to Z match in either case; the stock collation also
 * matches letters that differ in an accent, and that is left out. `parts` is the pattern, already cut. */
static int like_matches(const struct pattern_part* parts, u64 part_count, const char* name, u64 name_length) {
	/* reached[n] says the parts so far can match the first n characters of the name. */
	static u8 reached[MAXIMUM_NAME_CHARACTERS + 1];
	static u8 next[MAXIMUM_NAME_CHARACTERS + 1];
	static u64 offsets[MAXIMUM_NAME_CHARACTERS + 1];
	u64 characters = 0;
	u64 offset = 0;
	while (offset < name_length && characters < MAXIMUM_NAME_CHARACTERS) {
		offsets[characters++] = offset;
		offset += character_length(name + offset, name_length - offset);
	}
	if (offset < name_length) {
		return 0;
	}
	offsets[characters] = name_length;
	for (u64 place = 0; place <= characters; place++) {
		reached[place] = place == 0;
	}
	for (u64 part = 0; part < part_count; part++) {
		for (u64 place = 0; place <= characters; place++) {
			next[place] = 0;
		}
		for (u64 place = 0; place <= characters; place++) {
			if (!reached[place]) {
				continue;
			}
			if (parts[part].kind == PATTERN_ANY_RUN) {
				for (u64 later = place; later <= characters; later++) {
					next[later] = 1;
				}
				break;
			}
			if (place == characters) {
				continue;
			}
			if (parts[part].kind == PATTERN_ANY_ONE || same_letter(parts[part].bytes,
			                                                       parts[part].length,
			                                                       name + offsets[place],
			                                                       offsets[place + 1] - offsets[place])) {
				next[place + 1] = 1;
			}
		}
		for (u64 place = 0; place <= characters; place++) {
			reached[place] = next[place];
		}
	}
	return reached[characters];
}

/* 1 when `left` comes at or before `right` with A to Z taken as a to z, by their bytes: the order of the
 * characters' numbers. The stock collation's own order is not kept. */
static int folded_at_most(const char* left, u64 left_length, const char* right, u64 right_length) {
	for (u64 index = 0; index < left_length && index < right_length; index++) {
		u8 left_byte = (u8)fold_letter(left[index]);
		u8 right_byte = (u8)fold_letter(right[index]);
		if (left_byte != right_byte) {
			return left_byte < right_byte;
		}
	}
	return left_length <= right_length;
}

static struct pattern_part search_parts[MAXIMUM_PATTERN];
static u64 search_part_count;

/* Cuts a search's text into the pattern names are held against: the text without the spaces at its two ends,
 * then any run of characters, so a name that starts with it. A backslash that ends the text takes that last per
 * cent sign as itself. 0 when the text is empty, which finds nothing, or too long to cut, which fails. */
static int cut_search_pattern(const struct value* given) {
	static char pattern[MAXIMUM_NAME_CHARACTERS + 8];
	const char* text = given->text;
	u64 length = given->text_length;
	while (length > 0 && text[0] == ' ') {
		text++;
		length--;
	}
	while (length > 0 && text[length - 1] == ' ') {
		length--;
	}
	if (length == 0) {
		return 0;
	}
	if (length > MAXIMUM_NAME_CHARACTERS) {
		action_failed = 1;
		return 0;
	}
	memcpy(pattern, text, length);
	pattern[length++] = '%';
	search_part_count = 0;
	u64 offset = 0;
	while (offset < length) {
		if (search_part_count >= MAXIMUM_PATTERN) {
			action_failed = 1;
			return 0;
		}
		struct pattern_part* part = &search_parts[search_part_count++];
		part->kind = pattern[offset] == '%'   ? PATTERN_ANY_RUN
		             : pattern[offset] == '_' ? PATTERN_ANY_ONE
		                                      : PATTERN_LITERAL;
		if (pattern[offset] == '\\' && offset + 1 < length) {
			offset++;
		}
		part->bytes = pattern + offset;
		part->length = character_length(pattern + offset, length - offset);
		offset += part->length;
	}
	return 1;
}

/* What a search answers when it found nothing: its two record sets, both empty. */
static void answer_nothing_found(void) {
	open_record_set();
	close_record_set();
	open_record_set();
	close_record_set();
}

struct found_row {
	u64 index;
	struct celestial_row row;
};

static struct found_row search_found[SEARCH_LIMIT + 1];
static u64 found_count;

/* 1 when the first object goes before the second: by rising type, then by name, then by index. */
static int found_before(const struct found_row* first, const struct found_row* second) {
	if (first->row.type != second->row.type) {
		return first->row.type < second->row.type;
	}
	int first_at_most =
	    folded_at_most(first->row.name, first->row.name_length, second->row.name, second->row.name_length);
	int second_at_most =
	    folded_at_most(second->row.name, second->row.name_length, first->row.name, first->row.name_length);
	if (first_at_most != second_at_most) {
		return first_at_most;
	}
	return first->index < second->index;
}

/* Keeps the object among the first ten found, in their order. `search_found[found_count]` holds it on entry. */
static void keep_found(void) {
	u64 place = found_count;
	while (place > 0 && found_before(&search_found[place], &search_found[place - 1])) {
		struct found_row moved = search_found[place];
		search_found[place] = search_found[place - 1];
		search_found[place - 1] = moved;
		place--;
	}
	if (found_count < SEARCH_LIMIT) {
		found_count++;
	}
}

/* What the ten columns of a search row are read from. */
struct search_columns {
	u64 object_class;
	u64 index;
	u64 parent_class;
	u64 parent_index;
	u64 flags;
	u64 event_count;
	const char* name_column; /* the name's own column, which the class names */
	const char* name;
	u64 name_length;
	u64 type;
	u64 subtype;
	u64 fiction;
};

/* The ten columns a search row and an ancestor row share. The flags are the stored ones. */
static void put_search_columns(const struct search_columns* columns) {
	open_column_row();
	put(&body, "\"ObjectHead_wClass_Parent\":");
	put_unsigned(&body, columns->parent_class);
	put(&body, ",\"ObjectHead_twParentIx\":");
	put_unsigned(&body, columns->parent_index);
	put(&body, ",\"ObjectHead_wClass_Object\":");
	put_unsigned(&body, columns->object_class);
	put(&body, ",\"ObjectHead_twObjectIx\":");
	put_unsigned(&body, columns->index);
	put(&body, ",\"ObjectHead_wFlags\":");
	put_unsigned(&body, columns->flags);
	put(&body, ",\"ObjectHead_twEventIz\":");
	put_unsigned(&body, columns->event_count);
	put(&body, ",");
	put_string(&body, columns->name_column, length_of(columns->name_column));
	put(&body, ":");
	put_string(&body, columns->name, columns->name_length);
	put(&body, ",\"Type_bType\":");
	put_unsigned(&body, columns->type);
	put(&body, ",\"Type_bSubtype\":");
	put_unsigned(&body, columns->subtype);
	put(&body, ",\"Type_bFiction\":");
	put_unsigned(&body, columns->fiction);
}

static void put_celestial_search_columns(u64 index, const struct celestial_row* row) {
	struct search_columns columns = {
		CLASS_CELESTIAL,      index,     row->parent_class, row->parent_index, row->flags,   row->event_count,
		"Name_wsRMCObjectId", row->name, row->name_length,  row->type,         row->subtype, row->fiction
	};
	put_search_columns(&columns);
}

/* search_RMCObject, as it was meant (design/stock/celestial.md 4.3 and 6 C1 to C3): the celestial objects under
 * the object named whose name starts with the text and whose type is above the object's and at most a
 * satellite's, the first ten by rising type and then by name, and then the celestial objects above each of
 * them. No persona and no right is needed, and the three coordinates are read by nothing.
 *
 * The objects under the one named are reached through the child rows, so nothing outside it is read. */
static void celestial_search(void) {
	static const struct parameter parameters[5] = { { "twRMCObjectIx", KIND_BIG_INTEGER, 0 },
		                                            { "dX", KIND_DOUBLE, 0 },
		                                            { "dY", KIND_DOUBLE, 0 },
		                                            { "dZ", KIND_DOUBLE, 0 },
		                                            { "sText", KIND_TEXT, 48 } };
	static struct celestial_row top;
	struct value values[5];
	convert_all(parameters, 5, values);
	if (request_unusable) {
		return;
	}
	if (values[0].is_null || values[0].integer <= 0 || !read_celestial((u64)values[0].integer, &top)) {
		add_error(1, "twRMCObjectIx", " is invalid");
		return;
	}
	if (!cut_search_pattern(&values[4])) {
		answer_nothing_found();
		return;
	}

	found_count = 0;
	wait_for((u64)values[0].integer);
	while (waiting_count > 0 && !action_failed) {
		u64 above = take_waiting(0, CLASS_CELESTIAL, CLASS_CELESTIAL, 0);
		list_children(CLASS_CELESTIAL, above, CLASS_CELESTIAL);
		if (above == (u64)values[0].integer) {
			continue;
		}
		struct found_row* candidate = &search_found[found_count];
		candidate->index = above;
		if (!read_celestial(above, &candidate->row)) {
			action_failed = 1;
			return;
		}
		if (candidate->row.type > top.type && candidate->row.type <= CELESTIAL_SATELLITE &&
		    like_matches(search_parts, search_part_count, candidate->row.name, candidate->row.name_length)) {
			keep_found();
		}
	}
	if (action_failed) {
		return;
	}
	open_record_set();
	for (u64 place = 0; place < found_count; place++) {
		put_celestial_search_columns(search_found[place].index, &search_found[place].row);
		/* Two to the power of twice the type less seven, made from its bits. */
		put(&body, ",\"dFactor\":");
		put_double(&body, (u64)(1023 + 2 * ((i64)search_found[place].row.type - 7)) << 52);
		put(&body, ",\"dDistance\":-1}");
	}
	close_record_set();
	open_record_set();
	for (u64 place = 0; place < found_count && !action_failed; place++) {
		static struct celestial_row ancestor;
		u64 parent_class = search_found[place].row.parent_class;
		u64 parent_index = search_found[place].row.parent_index;
		u64 number = 1;
		while (parent_class == CLASS_CELESTIAL && read_celestial(parent_index, &ancestor)) {
			/* A celestial object is never moved, so the way up ends; the bound is against a damaged map. */
			if (number > MAXIMUM_WAITING) {
				action_failed = 1;
				return;
			}
			put_celestial_search_columns(parent_index, &ancestor);
			put(&body, ",\"nAncestor\":");
			put_unsigned(&body, number++);
			put(&body, "}");
			parent_class = ancestor.parent_class;
			parent_index = ancestor.parent_index;
		}
	}
	close_record_set();
}

/* ---- the attribute setters ------------------------------------------------------------------------------- */

static struct physical_row target;
static u64 target_index;

/* The head every set_RMPObject_<Attribute> shares: the parameters, then call_RMPObject_Validate. 1 when the
 * object is in `target` and may be written. `values[0]` is the object's index. */
static int begin_physical_setter(const struct parameter* parameters, int count, struct value* values) {
	convert_all(&PHYSICAL_INDEX_PARAMETER, 1, &values[0]);
	convert_all(parameters, count, &values[1]);
	if (request_unusable || writer_refused(CLASS_PHYSICAL, values[0].integer, "twRMPObjectIx")) {
		return 0;
	}
	target_index = (u64)values[0].integer;
	return read_physical(target_index, &target);
}

/* set_RMPObject_Name */
static void physical_name(void) {
	struct value values[2];
	if (!begin_physical_setter(&NAME_PARAMETER, 1, values)) {
		return;
	}
	if (values[1].is_null) {
		add_error(21, "Name_wsRMPObjectId", " is NULL");
		return;
	}
	u64 event_count = target.event_count++;
	target.name_length = store_text(target.name, &values[1]);
	write_physical(target_index, &target);
	struct text event = begin_change_event("NAME", CLASS_PHYSICAL, target_index, event_count);
	put(&event, "\"wsName\":");
	put_string(&event, target.name, target.name_length);
	push_change_event(&event);
}

/* set_RMPObject_Type */
static void physical_type(void) {
	struct value values[5];
	if (!begin_physical_setter(TYPE_PARAMETERS, 4, values)) {
		return;
	}
	check_type(&values[1], (i64)target.subtype, target.parent_class, target.parent_index);
	if (error_count != 0 || action_failed) {
		return;
	}
	write_physical_facts(0, target_index, &target);
	u64 event_count = target.event_count++;
	store_type(&target, &values[1]);
	write_physical(target_index, &target);
	write_physical_facts(1, target_index, &target);
	struct text event = begin_change_event("TYPE", CLASS_PHYSICAL, target_index, event_count);
	put_type_members(&event, target.type, target.subtype, target.fiction, target.movable);
	push_change_event(&event);
}

/* set_RMPObject_Resource. The event's form follows the subtype the object has: an attachment point sends
 * sAttachment. */
static void physical_resource(void) {
	struct value values[4];
	if (!begin_physical_setter(RESOURCE_PARAMETERS, 3, values)) {
		return;
	}
	check_resource(&values[1]);
	if (error_count != 0) {
		return;
	}
	u64 event_count = target.event_count++;
	store_resource(&target, &values[1]);
	write_physical(target_index, &target);
	struct text event = begin_change_event("RESOURCE", CLASS_PHYSICAL, target_index, event_count);
	put_resource_members(&event,
	                     target.subtype,
	                     target.resource,
	                     target.resource_name,
	                     target.resource_name_length,
	                     target.reference,
	                     target.reference_length);
	push_change_event(&event);
}

/* set_RMPObject_Transform */
static void physical_transform(void) {
	struct value values[11];
	if (!begin_physical_setter(TRANSFORM_PARAMETERS, 10, values)) {
		return;
	}
	check_transform(&values[1]);
	if (error_count != 0) {
		return;
	}
	u64 event_count = target.event_count++;
	store_transform(&target, &values[1]);
	write_physical(target_index, &target);
	struct text event = begin_change_event("TRANSFORM", CLASS_PHYSICAL, target_index, event_count);
	put_transform_members(&event, target.transform);
	push_change_event(&event);
}

/* set_RMPObject_Bound */
static void physical_bound(void) {
	struct value values[4];
	if (!begin_physical_setter(BOUND_PARAMETERS, 3, values)) {
		return;
	}
	check_bound(&values[1]);
	if (error_count != 0) {
		return;
	}
	u64 event_count = target.event_count++;
	store_bound(&target, &values[1]);
	write_physical(target_index, &target);
	struct text event = begin_change_event("BOUND", CLASS_PHYSICAL, target_index, event_count);
	put(&event, "\"dd3Bound\":");
	put_list(&event, target.bound, 3);
	push_change_event(&event);
}

/* set_RMPObject_Owner. As written the stock procedure cannot succeed; this is what its text and the vendor's
 * pages mean: the owner is stored, no event is queued and the count of events stays. */
static void physical_owner(void) {
	struct value values[2];
	if (!begin_physical_setter(&OWNER_PARAMETER, 1, values)) {
		return;
	}
	check_owner(&values[1]);
	if (error_count != 0) {
		return;
	}
	target.owner = values[1].integer;
	write_physical(target_index, &target);
}

/* set_RMRoot_Name */
static void root_name(void) {
	static const struct parameter name_parameter = { "Name_wsRMRootId", KIND_TEXT, 48 };
	struct value index;
	struct value name;
	convert_all(&ROOT_INDEX_PARAMETER, 1, &index);
	convert_all(&name_parameter, 1, &name);
	if (request_unusable || writer_refused(CLASS_ROOT, index.integer, "twRMRootIx")) {
		return;
	}
	if (name.is_null) {
		add_error(21, "Name_wsRMRootId", " is NULL");
		return;
	}
	static struct root_row root;
	if (!read_root((u64)index.integer, &root)) {
		action_failed = 1;
		return;
	}
	u64 event_count = root.event_count++;
	root.name_length = store_text(root.name, &name);
	write_root((u64)index.integer, &root);
	struct text event = begin_change_event("NAME", CLASS_ROOT, (u64)index.integer, event_count);
	put(&event, "\"wsName\":");
	put_string(&event, root.name, root.name_length);
	push_change_event(&event);
}

/* set_RMRoot_Owner: as a physical object's. */
static void root_owner(void) {
	struct value index;
	struct value owner;
	convert_all(&ROOT_INDEX_PARAMETER, 1, &index);
	convert_all(&OWNER_PARAMETER, 1, &owner);
	if (request_unusable || writer_refused(CLASS_ROOT, index.integer, "twRMRootIx")) {
		return;
	}
	check_owner(&owner);
	if (error_count != 0) {
		return;
	}
	static struct root_row root;
	if (!read_root((u64)index.integer, &root)) {
		action_failed = 1;
		return;
	}
	root.owner = owner.integer;
	write_root((u64)index.integer, &root);
}

/* ---- open and close ----------------------------------------------------------------------------------------- */

/* The values of a new physical object, in the order every open action sends them, after the parent's index. */
enum { OPEN_NAME = 1, OPEN_TYPE = 2, OPEN_OWNER = 6, OPEN_RESOURCE = 7, OPEN_TRANSFORM = 10, OPEN_BOUND = 20 };

static void put_open_event(u64 parent_class,
                           u64 parent_index,
                           u64 child_index,
                           u64 event_count,
                           const struct physical_row* row) {
	struct text event =
	    begin_event("RMPOBJECT_OPEN", parent_class, parent_index, CLASS_PHYSICAL, child_index, FLAG_OPEN, event_count);
	event_child(&event);
	put_physical_members(&event, row);
	push_event(&event);
}

static void put_close_event(u64 parent_class, u64 parent_index, u64 child_index, u64 event_count) {
	struct text event = begin_event(
	    "RMPOBJECT_CLOSE", parent_class, parent_index, CLASS_PHYSICAL, child_index, FLAG_CLOSE, event_count);
	event_child(&event);
	push_event(&event);
}

/* set_RMRoot_RMPObject_Open, set_RMTObject_RMPObject_Open and set_RMPObject_RMPObject_Open: all six validators
 * run and their errors accumulate; then the parent's count advances, the row is made, and one open event names
 * the new child. A terrestrial parent must be a parcel, which the rules say. */
static void open_physical(u64 parent_class, const struct parameter* parent_parameter) {
	struct value values[23];
	convert_all(parent_parameter, 1, &values[0]);
	convert_all(&NAME_PARAMETER, 1, &values[OPEN_NAME]);
	convert_all(TYPE_PARAMETERS, 4, &values[OPEN_TYPE]);
	convert_all(&OWNER_PARAMETER, 1, &values[OPEN_OWNER]);
	convert_all(RESOURCE_PARAMETERS, 3, &values[OPEN_RESOURCE]);
	convert_all(TRANSFORM_PARAMETERS, 10, &values[OPEN_TRANSFORM]);
	convert_all(BOUND_PARAMETERS, 3, &values[OPEN_BOUND]);
	if (request_unusable || writer_refused(parent_class, values[0].integer, parent_parameter->name)) {
		return;
	}
	u64 parent_index = (u64)values[0].integer;
	if (values[OPEN_NAME].is_null) {
		add_error(21, "Name_wsRMPObjectId", " is NULL");
	}
	check_type(&values[OPEN_TYPE], -1, parent_class, parent_index);
	check_owner(&values[OPEN_OWNER]);
	check_resource(&values[OPEN_RESOURCE]);
	check_transform(&values[OPEN_TRANSFORM]);
	check_bound(&values[OPEN_BOUND]);
	if (error_count != 0 || action_failed) {
		return;
	}
	u64 event_count = 0;
	if (!advance(parent_class, parent_index, &event_count)) {
		add_error(-1, "Failed to insert RMPObject", "");
		return;
	}
	u64 opened = take_counter("next", CLASS_PHYSICAL, 2, index_base());
	static struct physical_row row;
	row.parent_class = parent_class;
	row.parent_index = parent_index;
	row.event_count = 0;
	row.flags = FLAG_FULL;
	row.name_length = store_text(row.name, &values[OPEN_NAME]);
	store_type(&row, &values[OPEN_TYPE]);
	row.owner = values[OPEN_OWNER].integer;
	store_resource(&row, &values[OPEN_RESOURCE]);
	store_transform(&row, &values[OPEN_TRANSFORM]);
	store_bound(&row, &values[OPEN_BOUND]);
	write_physical(opened, &row);
	write_child(1, parent_class, parent_index, CLASS_PHYSICAL, opened);
	write_physical_facts(1, opened, &row);
	put_open_event(parent_class, parent_index, opened, event_count, &row);

	open_record_set();
	put(&body, "{\"twRMPObjectIx\":");
	put_unsigned(&body, opened);
	put(&body, "}");
	close_record_set();
}

/* Whether a physical object is above itself, which a move can make it. The walk goes up from the object. It
 * ends at an object with no physical parent, at the object itself, or at a place it has been before: a mark is
 * left at every power of two steps, so a cycle the object hangs below is seen too. */
static int physical_above_itself(u64 index) {
	static struct physical_row row;
	u64 at = index;
	u64 mark = index;
	u64 taken = 0;
	u64 limit = 1;
	for (;;) {
		if (!read_physical(at, &row) || row.parent_class != CLASS_PHYSICAL) {
			return 0;
		}
		at = row.parent_index;
		if (at == index) {
			return 1;
		}
		if (at == mark) {
			return 0;
		}
		if (++taken == limit) {
			mark = at;
			taken = 0;
			limit *= 2;
		}
	}
}

static int close_stopped(void) {
	return action_failed || request_unusable;
}

/* The object a close has just taken is as far down as a close goes, or its children are one level further down. */
static int too_deep(void) {
	if (waiting_level[waiting_count] >= CLOSE_LEVELS) {
		request_unusable = 1;
		return 1;
	}
	level_listed = (u16)(waiting_level[waiting_count] + 1);
	return 0;
}

/* Deletes a physical object and every physical object under it. An object is deleted as it is reached: when the
 * tree proves too deep the call is refused, and nothing a refused call wrote is kept. */
static void delete_subtree(u64 index) {
	u64 below = waiting_count;
	level_listed = 0;
	wait_for(index);
	while (waiting_count > below && !close_stopped()) {
		u64 next = take_waiting(below, CLASS_PHYSICAL, CLASS_PHYSICAL, 0);
		static struct physical_row row;
		if (!read_physical(next, &row)) {
			continue;
		}
		if (too_deep()) {
			return;
		}
		list_children(CLASS_PHYSICAL, next, CLASS_PHYSICAL);
		write_physical_facts(0, next, &row);
		write_child(0, row.parent_class, row.parent_index, CLASS_PHYSICAL, next);
		clear_object(CLASS_PHYSICAL, next);
	}
}

/* set_RMRoot_RMPObject_Close, set_RMTObject_RMPObject_Close and set_RMPObject_RMPObject_Close. Nothing checks
 * that the closed object is a child of the object the action names, and the stock behaviour is kept: any
 * physical object closes, with everything under it, and the one event is on the object named. An object that is
 * above itself does not close: the stock query that gathers what is under it never ends there, and the database
 * stops it and refuses the call. */
static void close_physical(u64 parent_class, const struct parameter* parent_parameter) {
	static const struct parameter parameters[2] = { { "twRMPObjectIx_Close", KIND_BIG_INTEGER, 0 },
		                                            { "bDeleteAll", KIND_TINY_INTEGER, 0 } };
	struct value values[3];
	convert_all(parent_parameter, 1, &values[0]);
	convert_all(parameters, 2, &values[1]);
	if (request_unusable || writer_refused(parent_class, values[0].integer, parent_parameter->name)) {
		return;
	}
	u64 parent_index = (u64)values[0].integer;
	i64 closed = values[1].integer;
	if (closed <= 0) {
		add_error(5, "twRMPObjectIx_Close", " is invalid");
		return;
	}
	if (values[2].integer == 0 && count_children(CLASS_PHYSICAL, (u64)closed, CLASS_PHYSICAL) != 0) {
		add_error(6, "twRMPObjectIx_Close", " is not empty");
		return;
	}
	if (!action_failed && physical_above_itself((u64)closed)) {
		request_unusable = 1;
		return;
	}
	u64 event_count = 0;
	if (action_failed || !object_exists(CLASS_PHYSICAL, closed) || !advance(parent_class, parent_index, &event_count)) {
		add_error(-1, "Failed to delete RMPObject", "");
		return;
	}
	delete_subtree((u64)closed);
	if (request_unusable) {
		return;
	}
	put_close_event(parent_class, parent_index, (u64)closed, event_count);
}

/* set_RMPObject_Parent: a close on the old parent, the move, an open on the new parent, in that order.
 * Nothing checks for a cycle, and the stock behaviour is kept: an object may be moved under itself or under
 * its own descendant. The object's own count, transform and descendants are untouched. It moves under a root, a
 * physical object, or a terrestrial object that is a parcel. */
static void physical_parent(void) {
	static const struct parameter parameters[2] = { { "wClass", KIND_SMALL_INTEGER, 0 },
		                                            { "twObjectIx", KIND_BIG_INTEGER, 0 } };
	struct value values[3];
	if (!begin_physical_setter(parameters, 2, values)) {
		return;
	}
	i64 new_class = values[1].is_null ? -1 : values[1].integer;
	int has_index = !values[2].is_null;
	i64 new_index = values[2].integer;
	const char* refusal = 0;
	if (new_class == (i64)target.parent_class && has_index && new_index == (i64)target.parent_index) {
		refusal = "The new parent is the same as the current parent";
	} else if (new_class == CLASS_ROOT || new_class == CLASS_TERRESTRIAL || new_class == CLASS_PHYSICAL) {
		if (!has_index || !object_exists((u64)new_class, new_index)) {
			refusal = "twObjectIx is invalid";
		}
	} else {
		refusal = "wClass is invalid";
	}
	if (refusal != 0) {
		add_error(99, refusal, "");
		return;
	}
	if (new_class == CLASS_TERRESTRIAL) {
		/* The one rule a move adds: a terrestrial parent must be a parcel. The rules say so. */
		add_type_violations(CLASS_TERRESTRIAL, (u64)new_index, CLASS_PHYSICAL, target.type, target.subtype);
		if (error_count != 0 || action_failed) {
			return;
		}
	}
	u64 old_class = target.parent_class;
	u64 old_index = target.parent_index;
	u64 close_count = 0;
	u64 open_count = 0;
	if (!advance(old_class, old_index, &close_count)) {
		add_error(-1, "Failed to update old parent", "");
		return;
	}
	/* Read again: the old parent may be the object itself. */
	if (!read_physical(target_index, &target)) {
		action_failed = 1;
		return;
	}
	write_physical_facts(0, target_index, &target);
	write_child(0, old_class, old_index, CLASS_PHYSICAL, target_index);
	target.parent_class = (u64)new_class;
	target.parent_index = (u64)new_index;
	write_physical(target_index, &target);
	write_child(1, target.parent_class, target.parent_index, CLASS_PHYSICAL, target_index);
	write_physical_facts(1, target_index, &target);
	if (!advance(target.parent_class, target.parent_index, &open_count)) {
		add_error(-3, "Failed to update new parent", "");
		return;
	}
	put_close_event(old_class, old_index, target_index, close_count);
	put_open_event(target.parent_class, target.parent_index, target_index, open_count, &target);
}

/* ---- celestial objects: the checks their procedures share -------------------------------------------------- */

static const struct parameter CELESTIAL_NAME_PARAMETER = { "Name_wsRMCObjectId", KIND_TEXT, 48 };
static const struct parameter ORBIT_SPIN_PARAMETERS[4] = { { "Orbit_Spin_dttxPeriod", KIND_BIG_INTEGER, 0 },
	                                                       { "Orbit_Spin_dttxOrigin", KIND_BIG_INTEGER, 0 },
	                                                       { "Orbit_Spin_dA", KIND_DOUBLE, 0 },
	                                                       { "Orbit_Spin_dB", KIND_DOUBLE, 0 } };
static const struct parameter PROPERTY_PARAMETERS[PROPERTY_COUNT] = { { "Properties_fMass", KIND_SINGLE, 0 },
	                                                                  { "Properties_fGravity", KIND_SINGLE, 0 },
	                                                                  { "Properties_fColor", KIND_SINGLE, 0 },
	                                                                  { "Properties_fBrightness", KIND_SINGLE, 0 },
	                                                                  { "Properties_fReflectivity", KIND_SINGLE, 0 } };

/* A value that is NULL makes a comparison false, so only its own "is NULL" error is reported. */

static void check_present(const struct value* values, const struct parameter* parameters, int count) {
	for (int part = 0; part < count; part++) {
		if (values[part].is_null) {
			add_error(21, parameters[part].name, " is NULL or NaN");
		}
	}
}

static void check_not_negative(const struct value* value, const char* parameter) {
	if (value->is_null) {
		add_error(21, parameter, " is NULL or NaN");
	} else if (is_negative(value->bits)) {
		add_error(21, parameter, " is invalid");
	}
}

static void check_positive(const struct value* value, const char* parameter) {
	if (value->is_null) {
		add_error(21, parameter, " is NULL or NaN");
	} else if (!is_positive(value->bits)) {
		add_error(21, parameter, " is invalid");
	}
}

/* A period that turns: any whole number but zero, a negative one turning the other way. */
static void check_period(const struct value* period, const char* parameter) {
	if (period->is_null) {
		add_error(21, parameter, " is NULL");
	} else if (period->integer == 0) {
		add_error(21, parameter, " is invalid");
	}
}

/* An origin lies from zero to the size of the period. With no period it is not compared. */
static void check_origin(const struct value* origin, const struct value* period, const char* parameter) {
	if (origin->is_null) {
		add_error(21, parameter, " is NULL");
	} else if (!period->is_null) {
		u64 size = period->integer < 0 ? (u64)0 - (u64)period->integer : (u64)period->integer;
		if (origin->integer < 0 || (u64)origin->integer > size) {
			add_error(21, parameter, " is invalid");
		}
	}
}

/* The brightness and the reflectivity may have any sign: a negative one is not sent. */
static void check_properties(const struct value* properties) {
	check_not_negative(&properties[PROPERTY_MASS], "Properties_fMass");
	check_not_negative(&properties[PROPERTY_GRAVITY], "Properties_fGravity");
	check_not_negative(&properties[PROPERTY_COLOR], "Properties_fColor");
	check_present(&properties[PROPERTY_BRIGHTNESS], &PROPERTY_PARAMETERS[PROPERTY_BRIGHTNESS], 2);
}

/* ---- celestial objects: the attribute setters ------------------------------------------------------------ */

static struct celestial_row placed;
static u64 placed_index;

/* The head every set_RMCObject_<Attribute> shares: the parameters, then call_RMCObject_Validate. 1 when the
 * object is in `placed` and may be written. `values[0]` is the object's index. */
static int begin_celestial_setter(const struct parameter* parameters, int count, struct value* values) {
	convert_all(&CELESTIAL_INDEX_PARAMETER, 1, &values[0]);
	convert_all(parameters, count, &values[1]);
	if (request_unusable || writer_refused(CLASS_CELESTIAL, values[0].integer, "twRMCObjectIx")) {
		return 0;
	}
	placed_index = (u64)values[0].integer;
	return read_celestial(placed_index, &placed);
}

/* The tail they share: the count advances, the row is written, and one event is begun, whose members the
 * caller reads from the row as changed. */
static struct text end_celestial_setter(const char* type) {
	u64 event_count = placed.event_count++;
	write_celestial(placed_index, &placed);
	return begin_change_event(type, CLASS_CELESTIAL, placed_index, event_count);
}

static void push_placement_event(const char* type) {
	struct text event = end_celestial_setter(type);
	put_placement_members(&event, &placed);
	push_change_event(&event);
}

/* set_RMCObject_Name. An empty name is a name. */
static void celestial_name(void) {
	struct value values[2];
	if (!begin_celestial_setter(&CELESTIAL_NAME_PARAMETER, 1, values)) {
		return;
	}
	if (values[1].is_null) {
		add_error(21, "Name_wsRMCObjectId", " is NULL");
		return;
	}
	placed.name_length = store_text(placed.name, &values[1]);
	struct text event = end_celestial_setter("NAME");
	put(&event, "\"wsName\":");
	put_string(&event, placed.name, placed.name_length);
	push_change_event(&event);
}

/* set_RMCObject_Type always refuses: several columns mean other things for other types, so a new type would
 * misread them. The values are converted and the object validated first, and then nothing is looked at. */
static void celestial_type(void) {
	struct value values[4];
	if (!begin_celestial_setter(TYPE_PARAMETERS, 3, values)) {
		return;
	}
	add_error(21, "A celestial object's type can't be changed", "");
}

/* set_RMCObject_Owner: as a physical object's. */
static void celestial_owner(void) {
	struct value values[2];
	if (!begin_celestial_setter(&OWNER_PARAMETER, 1, values)) {
		return;
	}
	check_owner(&values[1]);
	if (error_count != 0) {
		return;
	}
	placed.owner = values[1].integer;
	write_celestial(placed_index, &placed);
}

/* set_RMCObject_Resource. The event's form follows the subtype the object has. */
static void celestial_resource(void) {
	struct value values[4];
	if (!begin_celestial_setter(RESOURCE_PARAMETERS, 3, values)) {
		return;
	}
	check_resource(&values[1]);
	if (error_count != 0) {
		return;
	}
	placed.resource = values[1].integer;
	placed.resource_name_length = store_text(placed.resource_name, &values[2]);
	placed.reference_length = store_text(placed.reference, &values[3]);
	struct text event = end_celestial_setter("RESOURCE");
	put_resource_members(&event,
	                     placed.subtype,
	                     placed.resource,
	                     placed.resource_name,
	                     placed.resource_name_length,
	                     placed.reference,
	                     placed.reference_length);
	push_change_event(&event);
}

/* set_RMCObject_Bound */
static void celestial_bound(void) {
	struct value values[4];
	if (!begin_celestial_setter(BOUND_PARAMETERS, 3, values)) {
		return;
	}
	check_bound(&values[1]);
	if (error_count != 0) {
		return;
	}
	for (int part = 0; part < 3; part++) {
		placed.bound[part] = values[1 + part].bits;
	}
	struct text event = end_celestial_setter("BOUND");
	put(&event, "\"dd3Bound\":");
	put_list(&event, placed.bound, 3);
	push_change_event(&event);
}

/* set_RMCObject_Properties. The brightness and the reflectivity of an object in orbit are its orbit's axis, and
 * stay. The event carries the mass, the gravity, the colour and the whole placement. A colour too large for
 * its text to be made is refused by the database. */
static void celestial_properties(void) {
	struct value values[1 + PROPERTY_COUNT];
	if (!begin_celestial_setter(PROPERTY_PARAMETERS, PROPERTY_COUNT, values)) {
		return;
	}
	check_properties(&values[1]);
	if (error_count != 0) {
		return;
	}
	if (color_too_large(values[1 + PROPERTY_COLOR].bits)) {
		request_unusable = 1;
		return;
	}
	int written = in_orbit(&placed) ? PROPERTY_BRIGHTNESS : PROPERTY_COUNT;
	for (int part = 0; part < written; part++) {
		placed.properties[part] = values[1 + part].bits;
	}
	struct text event = end_celestial_setter("PROPERTIES");
	put_property_members(&event, &placed);
	put(&event, ",");
	put_placement_members(&event, &placed);
	push_change_event(&event);
}

/* set_RMCObject_Rotation. Any four numbers are a rotation: nothing asks for a length of one. */
static void celestial_rotation(void) {
	struct value values[5];
	if (!begin_celestial_setter(&TRANSFORM_PARAMETERS[3], 4, values)) {
		return;
	}
	check_present(&values[1], &TRANSFORM_PARAMETERS[3], 4);
	if (error_count != 0) {
		return;
	}
	for (int part = 0; part < 4; part++) {
		placed.transform[3 + part] = values[1 + part].bits;
	}
	struct text event = end_celestial_setter("ROTATION");
	put(&event, "\"dq4Rotation\":");
	put_list(&event, &placed.transform[3], 4);
	push_change_event(&event);
}

/* set_RMCObject_Scale. Any three numbers are a scale: nothing asks for a sign. */
static void celestial_scale(void) {
	struct value values[4];
	if (!begin_celestial_setter(&TRANSFORM_PARAMETERS[7], 3, values)) {
		return;
	}
	check_present(&values[1], &TRANSFORM_PARAMETERS[7], 3);
	if (error_count != 0) {
		return;
	}
	for (int part = 0; part < 3; part++) {
		placed.transform[7 + part] = values[1 + part].bits;
	}
	struct text event = end_celestial_setter("SCALE");
	put(&event, "\"dd3Scale\":");
	put_list(&event, &placed.transform[7], 3);
	push_change_event(&event);
}

/* A ring is placed by `ring` alone and any other body by `precession` alone. */
static void check_placement_class(void) {
	if (is_ring(&placed)) {
		add_error(21, "A ring's placement is set by set_RMCObject_Ring", "");
	} else if (is_body_type(placed.type)) {
		add_error(21, "A body's placement is set by set_RMCObject_Precession", "");
	}
}

/* What four of the five placement actions do to the row before they write their own columns: an orbit's axis
 * is no brightness and no reflectivity, so both go to zero when the orbit goes. Then the three numbers are
 * the position, or the precession, and there is no period and no semi-axis until the caller sets one. */
static void place_anew(const struct value* position) {
	if (in_orbit(&placed)) {
		placed.properties[PROPERTY_BRIGHTNESS] = DOUBLE_ZERO;
		placed.properties[PROPERTY_REFLECTIVITY] = DOUBLE_ZERO;
	}
	placed.period = 0;
	placed.origin = 0;
	placed.orbit_spin[0] = DOUBLE_ZERO;
	placed.orbit_spin[1] = DOUBLE_ZERO;
	for (int part = 0; part < 3; part++) {
		placed.transform[part] = position == 0 ? DOUBLE_ZERO : position[part].bits;
	}
}

/* set_RMCObject_Position */
static void celestial_position(void) {
	struct value values[4];
	if (!begin_celestial_setter(TRANSFORM_PARAMETERS, 3, values)) {
		return;
	}
	check_placement_class();
	check_present(&values[1], TRANSFORM_PARAMETERS, 3);
	if (error_count != 0) {
		return;
	}
	place_anew(&values[1]);
	push_placement_event("POSITION");
}

/* set_RMCObject_Spin */
static void celestial_spin(void) {
	static const struct parameter parameters[5] = { { "Spin_dttxPeriod", KIND_BIG_INTEGER, 0 },
		                                            { "Spin_dttxOrigin", KIND_BIG_INTEGER, 0 },
		                                            { "Transform_Position_dX", KIND_DOUBLE, 0 },
		                                            { "Transform_Position_dY", KIND_DOUBLE, 0 },
		                                            { "Transform_Position_dZ", KIND_DOUBLE, 0 } };
	struct value values[6];
	if (!begin_celestial_setter(parameters, 5, values)) {
		return;
	}
	check_placement_class();
	check_period(&values[1], "Spin_dttxPeriod");
	check_origin(&values[2], &values[1], "Spin_dttxOrigin");
	check_present(&values[3], &parameters[2], 3);
	if (error_count != 0) {
		return;
	}
	place_anew(&values[3]);
	placed.period = values[1].integer;
	placed.origin = values[2].integer;
	push_placement_event("SPIN");
}

/* set_RMCObject_Orbit. An orbit keeps its precession where a position is kept and its axis, as two singles,
 * where the brightness and the reflectivity are kept: what those two held is lost. The axis is tested as the
 * doubles sent. */
static void celestial_orbit(void) {
	static const struct parameter parameters[9] = { { "Orbit_dttxPeriod", KIND_BIG_INTEGER, 0 },
		                                            { "Orbit_dttxOrigin", KIND_BIG_INTEGER, 0 },
		                                            { "Orbit_dA", KIND_DOUBLE, 0 },
		                                            { "Orbit_dB", KIND_DOUBLE, 0 },
		                                            { "Orbit_Precession_dX", KIND_DOUBLE, 0 },
		                                            { "Orbit_Precession_dY", KIND_DOUBLE, 0 },
		                                            { "Orbit_Precession_dZ", KIND_DOUBLE, 0 },
		                                            { "Orbit_Axis_dX", KIND_DOUBLE, 0 },
		                                            { "Orbit_Axis_dY", KIND_DOUBLE, 0 } };
	struct value values[10];
	if (!begin_celestial_setter(parameters, 9, values)) {
		return;
	}
	check_placement_class();
	check_period(&values[1], "Orbit_dttxPeriod");
	check_origin(&values[2], &values[1], "Orbit_dttxOrigin");
	check_positive(&values[3], "Orbit_dA");
	check_positive(&values[4], "Orbit_dB");
	check_present(&values[5], &parameters[4], 5);
	if (error_count != 0) {
		return;
	}
	if (axis_outside(values[8].bits, values[9].bits)) {
		add_error(21, "Orbit_Axis", " is invalid");
		return;
	}
	if (number_refused) {
		request_unusable = 1;
		return;
	}
	placed.period = values[1].integer;
	placed.origin = values[2].integer;
	placed.orbit_spin[0] = values[3].bits;
	placed.orbit_spin[1] = values[4].bits;
	for (int part = 0; part < 3; part++) {
		placed.transform[part] = values[5 + part].bits;
	}
	for (int part = 0; part < 2; part++) {
		if (!to_single(values[8 + part].bits, &placed.properties[PROPERTY_BRIGHTNESS + part])) {
			placed.properties[PROPERTY_BRIGHTNESS + part] = DOUBLE_ZERO;
		}
	}
	push_placement_event("ORBIT");
}

/* set_RMCObject_Precession: of a body that is no ring. */
static void celestial_precession(void) {
	static const struct parameter parameters[3] = { { "Precession_dX", KIND_DOUBLE, 0 },
		                                            { "Precession_dY", KIND_DOUBLE, 0 },
		                                            { "Precession_dZ", KIND_DOUBLE, 0 } };
	struct value values[4];
	if (!begin_celestial_setter(parameters, 3, values)) {
		return;
	}
	if (is_ring(&placed)) {
		add_error(21, "A ring's placement is set by set_RMCObject_Ring", "");
	} else if (!is_body_type(placed.type)) {
		add_error(21, "The object isn't a body", "");
	}
	check_present(&values[1], parameters, 3);
	if (error_count != 0) {
		return;
	}
	place_anew(&values[1]);
	push_placement_event("PRECESSION");
}

/* set_RMCObject_Ring. A ring's outer radius is kept where an orbit's first semi-axis is kept, and its inner
 * radius where the second is. */
static void celestial_ring(void) {
	static const struct parameter parameters[2] = { { "Ring_dInner", KIND_DOUBLE, 0 },
		                                            { "Ring_dOuter", KIND_DOUBLE, 0 } };
	struct value values[3];
	if (!begin_celestial_setter(parameters, 2, values)) {
		return;
	}
	if (!is_ring(&placed)) {
		add_error(21, "The object isn't a ring", "");
	}
	check_positive(&values[1], "Ring_dInner");
	if (values[2].is_null) {
		add_error(21, "Ring_dOuter", " is NULL or NaN");
	} else if (!values[1].is_null && !is_greater(values[2].bits, values[1].bits)) {
		add_error(21, "Ring_dOuter", " is invalid");
	}
	if (error_count != 0) {
		return;
	}
	place_anew(0);
	placed.orbit_spin[0] = values[2].bits;
	placed.orbit_spin[1] = values[1].bits;
	push_placement_event("RING");
}

/* ---- celestial objects: open and close --------------------------------------------------------------------- */

/* The values of a new celestial object, in the order both open actions send them, after the parent's index. */
enum {
	CELESTIAL_OPEN_NAME = 1,
	CELESTIAL_OPEN_TYPE = 2,
	CELESTIAL_OPEN_OWNER = 5,
	CELESTIAL_OPEN_RESOURCE = 6,
	CELESTIAL_OPEN_TRANSFORM = 9,
	CELESTIAL_OPEN_ORBIT_SPIN = 19,
	CELESTIAL_OPEN_BOUND = 23,
	CELESTIAL_OPEN_PROPERTIES = 26,
	CELESTIAL_OPEN_COUNT = 31
};

/* call_RMCObject_Validate_Placement: a new object's placement must be the one form its type allows. It runs only
 * when no validator before it found anything, so every value here is there and in its own range. */
static void check_new_placement(const struct value* values) {
	u64 type = (u64)values[CELESTIAL_OPEN_TYPE].integer;
	u64 subtype = (u64)values[CELESTIAL_OPEN_TYPE + 1].integer;
	i64 period = values[CELESTIAL_OPEN_ORBIT_SPIN].integer;
	u64 first = values[CELESTIAL_OPEN_ORBIT_SPIN + 2].bits;
	u64 second = values[CELESTIAL_OPEN_ORBIT_SPIN + 3].bits;
	const struct value* position = &values[CELESTIAL_OPEN_TRANSFORM];
	int placed_somewhere = !is_zero(position[0].bits) || !is_zero(position[1].bits) || !is_zero(position[2].bits);
	int has_semi_axis = !is_zero(first) || !is_zero(second);
	if (type == CELESTIAL_DEBRIS && subtype == CELESTIAL_SUBTYPE_RING) {
		if (period != 0 || placed_somewhere) {
			add_error(21, "A ring has no orbit, spin or position", "");
		} else if (!is_positive(second) || !is_greater(first, second)) {
			add_error(21, "A ring needs 0 < Orbit_Spin_dB < Orbit_Spin_dA", "");
		}
	} else if (is_body_type(type)) {
		if (period != 0 || has_semi_axis) {
			add_error(21, "A body has no orbit or spin", "");
		}
	} else if (period != 0 && is_positive(first) && is_positive(second)) {
		/* An axis whose square is not finite is no axis either. */
		int refused_before = number_refused;
		number_refused = 0;
		int outside = axis_outside(values[CELESTIAL_OPEN_PROPERTIES + PROPERTY_BRIGHTNESS].bits,
		                           values[CELESTIAL_OPEN_PROPERTIES + PROPERTY_REFLECTIVITY].bits);
		if (outside || number_refused) {
			add_error(21, "An orbit's axis (Properties_fBrightness, Properties_fReflectivity) is invalid", "");
		}
		number_refused = refused_before;
	} else if (period != 0) {
		if (has_semi_axis) {
			add_error(21, "An orbit needs Orbit_Spin_dA and Orbit_Spin_dB, a spin neither", "");
		}
	} else if (has_semi_axis) {
		add_error(21, "A position has no Orbit_Spin_dA or Orbit_Spin_dB", "");
	}
}

/* An open or a close event on a parent, naming the child. The caller writes pChild's members, if any, and
 * calls push_event. */
static struct text begin_child_event(const char* type,
                                     u64 parent_class,
                                     u64 parent_index,
                                     u64 child_class,
                                     u64 child_index,
                                     u64 flags,
                                     u64 event_count) {
	struct text event = begin_event(type, parent_class, parent_index, child_class, child_index, flags, event_count);
	event_child(&event);
	return event;
}

/* An answer of one row that names the object made. */
static void answer_opened(const char* column, u64 opened) {
	open_record_set();
	open_column_row();
	put_string(&body, column, length_of(column));
	put(&body, ":");
	put_unsigned(&body, opened);
	put(&body, "}");
	close_record_set();
}

/* set_RMRoot_RMCObject_Open and set_RMCObject_RMCObject_Open: the eight validators all run and their errors
 * accumulate, and the placement is checked when they found nothing; then the parent's count advances, the row
 * is made, and one open event names the new child.
 *
 * Under a celestial parent the type must not rank above the parent's, which the rules say; a surface holds no
 * celestial object at all. Under a root no rule ties the type to the parent. */
static void open_celestial(u64 parent_class, const struct parameter* parent_parameter) {
	struct value values[CELESTIAL_OPEN_COUNT];
	convert_all(parent_parameter, 1, &values[0]);
	convert_all(&CELESTIAL_NAME_PARAMETER, 1, &values[CELESTIAL_OPEN_NAME]);
	convert_all(TYPE_PARAMETERS, 3, &values[CELESTIAL_OPEN_TYPE]);
	convert_all(&OWNER_PARAMETER, 1, &values[CELESTIAL_OPEN_OWNER]);
	convert_all(RESOURCE_PARAMETERS, 3, &values[CELESTIAL_OPEN_RESOURCE]);
	convert_all(TRANSFORM_PARAMETERS, 10, &values[CELESTIAL_OPEN_TRANSFORM]);
	convert_all(ORBIT_SPIN_PARAMETERS, 4, &values[CELESTIAL_OPEN_ORBIT_SPIN]);
	convert_all(BOUND_PARAMETERS, 3, &values[CELESTIAL_OPEN_BOUND]);
	convert_all(PROPERTY_PARAMETERS, PROPERTY_COUNT, &values[CELESTIAL_OPEN_PROPERTIES]);
	if (request_unusable || writer_refused(parent_class, values[0].integer, parent_parameter->name)) {
		return;
	}
	u64 parent_index = (u64)values[0].integer;
	const struct value* type = &values[CELESTIAL_OPEN_TYPE];
	const struct value* orbit_spin = &values[CELESTIAL_OPEN_ORBIT_SPIN];
	if (values[CELESTIAL_OPEN_NAME].is_null) {
		add_error(21, "Name_wsRMCObjectId", " is NULL");
	}
	if (type[0].is_null) {
		add_error(21, "Type_bType", " is NULL");
	}
	if (type[1].is_null) {
		add_error(21, "Type_bSubtype", " is NULL");
	}
	check_flag(&type[2], "Type_bFiction");
	if (parent_class == CLASS_CELESTIAL) {
		static struct celestial_row above;
		if (!read_celestial(parent_index, &above)) {
			action_failed = 1;
			return;
		}
		if (above.type == CELESTIAL_SURFACE) {
			add_error(21, "A surface can't have celestial children", "");
		} else if (!type[0].is_null) {
			add_type_violations(CLASS_CELESTIAL,
			                    parent_index,
			                    CLASS_CELESTIAL,
			                    (u64)type[0].integer,
			                    type[1].is_null ? TYPE_NOT_GIVEN : (u64)type[1].integer);
		}
	}
	check_owner(&values[CELESTIAL_OPEN_OWNER]);
	check_resource(&values[CELESTIAL_OPEN_RESOURCE]);
	check_transform(&values[CELESTIAL_OPEN_TRANSFORM]);
	if (orbit_spin[0].is_null) {
		add_error(21, "Orbit_Spin_dttxPeriod", " is NULL");
	}
	check_origin(&orbit_spin[1], &orbit_spin[0], "Orbit_Spin_dttxOrigin");
	check_not_negative(&orbit_spin[2], "Orbit_Spin_dA");
	check_not_negative(&orbit_spin[3], "Orbit_Spin_dB");
	check_bound(&values[CELESTIAL_OPEN_BOUND]);
	check_properties(&values[CELESTIAL_OPEN_PROPERTIES]);
	if (error_count == 0 && !action_failed) {
		check_new_placement(values);
	}
	if (error_count != 0 || action_failed || request_unusable) {
		return;
	}
	/* A colour too large for the text of the event to be made is refused by the database. By then the row has
	 * been given its index: nothing of the object is kept, and the index is not given out again. */
	if (color_too_large(values[CELESTIAL_OPEN_PROPERTIES + PROPERTY_COLOR].bits)) {
		take_counter("next", CLASS_CELESTIAL, 2, index_base());
		index_used = 1;
		request_unusable = 1;
		return;
	}
	u64 event_count = 0;
	if (!advance(parent_class, parent_index, &event_count)) {
		add_error(-1, "Failed to insert RMCObject", "");
		return;
	}
	u64 opened = take_counter("next", CLASS_CELESTIAL, 2, index_base());
	static struct celestial_row row;
	row.parent_class = parent_class;
	row.parent_index = parent_index;
	row.event_count = 0;
	row.flags = FLAG_FULL;
	row.name_length = store_text(row.name, &values[CELESTIAL_OPEN_NAME]);
	row.type = (u64)type[0].integer;
	row.subtype = (u64)type[1].integer;
	row.fiction = (u64)type[2].integer;
	row.owner = values[CELESTIAL_OPEN_OWNER].integer;
	row.resource = values[CELESTIAL_OPEN_RESOURCE].integer;
	row.resource_name_length = store_text(row.resource_name, &values[CELESTIAL_OPEN_RESOURCE + 1]);
	row.reference_length = store_text(row.reference, &values[CELESTIAL_OPEN_RESOURCE + 2]);
	for (int part = 0; part < 10; part++) {
		row.transform[part] = values[CELESTIAL_OPEN_TRANSFORM + part].bits;
	}
	row.period = orbit_spin[0].integer;
	row.origin = orbit_spin[1].integer;
	row.orbit_spin[0] = orbit_spin[2].bits;
	row.orbit_spin[1] = orbit_spin[3].bits;
	for (int part = 0; part < 3; part++) {
		row.bound[part] = values[CELESTIAL_OPEN_BOUND + part].bits;
	}
	for (int part = 0; part < PROPERTY_COUNT; part++) {
		row.properties[part] = values[CELESTIAL_OPEN_PROPERTIES + part].bits;
	}
	write_celestial(opened, &row);
	write_child(1, parent_class, parent_index, CLASS_CELESTIAL, opened);
	write_object_facts(1, CLASS_CELESTIAL, opened, parent_class, parent_index, row.type, row.subtype);
	struct text event = begin_child_event(
	    "RMCOBJECT_OPEN", parent_class, parent_index, CLASS_CELESTIAL, opened, FLAG_OPEN, event_count);
	put_celestial_members(&event, &row);
	push_event(&event);
	answer_opened("twRMCObjectIx", opened);
}

/* Deletes a terrestrial object, every terrestrial object under it, and every physical object under any of
 * those. No event is made for them. */
static void delete_terrestrial_subtree(u64 index) {
	u64 below = waiting_count;
	level_listed = 0;
	wait_for(index);
	while (waiting_count > below && !close_stopped()) {
		u64 next = take_waiting(below, CLASS_TERRESTRIAL, CLASS_TERRESTRIAL, CLASS_PHYSICAL);
		static struct terrestrial_row row;
		if (!read_terrestrial(next, &row)) {
			continue;
		}
		if (too_deep()) {
			return;
		}
		list_children(CLASS_TERRESTRIAL, next, CLASS_TERRESTRIAL);
		u64 first = waiting_count;
		list_children(CLASS_TERRESTRIAL, next, CLASS_PHYSICAL);
		for (u64 child = first; child < waiting_count && !close_stopped(); child++) {
			delete_subtree(waiting[child]);
		}
		waiting_count = first;
		write_object_facts(0, CLASS_TERRESTRIAL, next, row.parent_class, row.parent_index, row.type, row.subtype);
		write_child(0, row.parent_class, row.parent_index, CLASS_TERRESTRIAL, next);
		clear_geometry(next);
		clear_object(CLASS_TERRESTRIAL, next);
	}
}

/* Deletes a celestial object, every celestial object under it, and the terrestrial objects under any of those
 * with all that is under them. */
static void delete_celestial_subtree(u64 index) {
	u64 below = waiting_count;
	level_listed = 0;
	wait_for(index);
	while (waiting_count > below && !close_stopped()) {
		u64 next = take_waiting(below, CLASS_CELESTIAL, CLASS_CELESTIAL, CLASS_TERRESTRIAL);
		static struct celestial_row row;
		if (!read_celestial(next, &row)) {
			continue;
		}
		if (too_deep()) {
			return;
		}
		list_children(CLASS_CELESTIAL, next, CLASS_CELESTIAL);
		u64 first = waiting_count;
		list_children(CLASS_CELESTIAL, next, CLASS_TERRESTRIAL);
		for (u64 child = first; child < waiting_count && !close_stopped(); child++) {
			delete_terrestrial_subtree(waiting[child]);
		}
		waiting_count = first;
		write_object_facts(0, CLASS_CELESTIAL, next, row.parent_class, row.parent_index, row.type, row.subtype);
		write_child(0, row.parent_class, row.parent_index, CLASS_CELESTIAL, next);
		clear_object(CLASS_CELESTIAL, next);
	}
}

/* set_RMRoot_RMCObject_Close and set_RMCObject_RMCObject_Close. Nothing checks that the closed object is a
 * child of the object the action names, or that it is not that object itself, and the stock behaviour is kept:
 * any celestial object closes, with everything under it, and the one event is on the object named. An object
 * that holds a celestial or a terrestrial child closes only when all is to be deleted. */
static void close_celestial(u64 parent_class, const struct parameter* parent_parameter) {
	static const struct parameter parameters[2] = { { "twRMCObjectIx_Close", KIND_BIG_INTEGER, 0 },
		                                            { "bDeleteAll", KIND_TINY_INTEGER, 0 } };
	struct value values[3];
	convert_all(parent_parameter, 1, &values[0]);
	convert_all(parameters, 2, &values[1]);
	if (request_unusable || writer_refused(parent_class, values[0].integer, parent_parameter->name)) {
		return;
	}
	u64 parent_index = (u64)values[0].integer;
	i64 closed = values[1].integer;
	if (closed <= 0) {
		add_error(5, "twRMCObjectIx_Close", " is invalid");
		return;
	}
	if (values[2].integer == 0 && count_celestial_children((u64)closed) != 0) {
		add_error(6, "twRMCObjectIx_Close", " is not empty");
		return;
	}
	u64 event_count = 0;
	if (action_failed || !object_exists(CLASS_CELESTIAL, closed) ||
	    !advance(parent_class, parent_index, &event_count)) {
		add_error(-1, "Failed to delete RMCObject", "");
		return;
	}
	delete_celestial_subtree((u64)closed);
	if (request_unusable) {
		return;
	}
	struct text event = begin_child_event(
	    "RMCOBJECT_CLOSE", parent_class, parent_index, CLASS_CELESTIAL, (u64)closed, FLAG_CLOSE, event_count);
	push_event(&event);
}

/* ---- terrestrial objects: matrices ------------------------------------------------------------------------- */

/* Every terrestrial object keeps the matrix that takes its own frame to the frame of the top terrestrial object,
 * and the inverse of it (design/stock/matrix.md). Each cell is worked in the order the stock text writes it, one
 * call a step, so each is rounded where the stock database rounds it. */

static u64 twice(u64 left, u64 right) {
	return multiply(multiply(DOUBLE_TWO, left), right);
}

static u64 squares(u64 first, u64 second, u64 third) {
	return add(add(multiply(first, first), multiply(second, second)), multiply(third, third));
}

static void identity_matrix(u64* cells) {
	for (int place = 0; place < 16; place++) {
		cells[place] = place % 5 == 0 ? DOUBLE_ONE : DOUBLE_ZERO;
	}
}

/* The product of two matrices. Each cell is four products added from the left. `product` is neither of them. */
static void matrix_product(const u64* left, const u64* right, u64* product) {
	for (int row = 0; row < 4; row++) {
		for (int column = 0; column < 4; column++) {
			u64 sum = multiply(left[4 * row], right[column]);
			for (int step = 1; step < 4; step++) {
				sum = add(sum, multiply(left[4 * row + step], right[4 * step + column]));
			}
			product[4 * row + column] = sum;
		}
	}
}

/* call_RMTMatrix_Nul: the matrix of an object with no coordinates is its parent's, then its translation, its
 * rotation and its scale, in that order. `frame` is the identity when the parent is no terrestrial object. The
 * four numbers of the rotation are used as given, whatever their length. */
static void matrix_of_transform(const u64* frame, const u64* transform, u64* cells) {
	u64 x = transform[3];
	u64 y = transform[4];
	u64 z = transform[5];
	u64 w = transform[6];
	u64 step[16];
	u64 moved[16];
	u64 turned[16];
	identity_matrix(step);
	step[3] = transform[0];
	step[7] = transform[1];
	step[11] = transform[2];
	matrix_product(frame, step, moved);
	identity_matrix(step);
	step[0] = subtract(subtract(DOUBLE_ONE, twice(y, y)), twice(z, z));
	step[1] = subtract(twice(x, y), twice(z, w));
	step[2] = add(twice(x, z), twice(y, w));
	step[4] = add(twice(x, y), twice(z, w));
	step[5] = subtract(subtract(DOUBLE_ONE, twice(x, x)), twice(z, z));
	step[6] = subtract(twice(y, z), twice(x, w));
	step[8] = subtract(twice(x, z), twice(y, w));
	step[9] = add(twice(y, z), twice(x, w));
	step[10] = subtract(subtract(DOUBLE_ONE, twice(x, x)), twice(y, y));
	matrix_product(moved, step, turned);
	identity_matrix(step);
	step[0] = transform[7];
	step[5] = transform[8];
	step[10] = transform[9];
	matrix_product(turned, step, cells);
}

/* The last row of every matrix a kind of coordinates builds, and the zeros a caller does not write. */
static void clear_matrix(u64* cells) {
	for (int place = 0; place < 16; place++) {
		cells[place] = place == 15 ? DOUBLE_ONE : DOUBLE_ZERO;
	}
}

/* call_RMTMatrix_Cyl: on a cylinder about the Z axis, at an angle whose cosine and sine these are. The object's
 * own X runs along the angle, its Y along the axis, its Z away from the axis. A negative radius faces inward. */
static void matrix_of_cylindrical(u64 cosine, u64 sine, u64 height, u64 radius, u64* cells) {
	u64 outward = is_negative(radius) ? negate(DOUBLE_ONE) : DOUBLE_ONE;
	u64 distance = is_negative(radius) ? negate(radius) : radius;
	clear_matrix(cells);
	cells[0] = multiply(outward, negate(sine));
	cells[2] = multiply(outward, cosine);
	cells[3] = multiply(distance, cosine);
	cells[4] = multiply(outward, cosine);
	cells[6] = multiply(outward, sine);
	cells[7] = multiply(distance, sine);
	cells[9] = DOUBLE_ONE;
	cells[11] = height;
}

/* call_RMTMatrix_Geo: on a sphere whose north pole is on the Z axis. The object's own X runs east, its Y north,
 * its Z up. A negative radius faces inward. */
static void matrix_of_geographic(u64 cosine_latitude,
                                 u64 sine_latitude,
                                 u64 cosine_longitude,
                                 u64 sine_longitude,
                                 u64 radius,
                                 u64* cells) {
	u64 outward = is_negative(radius) ? negate(DOUBLE_ONE) : DOUBLE_ONE;
	u64 distance = is_negative(radius) ? negate(radius) : radius;
	u64 up = multiply(outward, cosine_latitude);
	u64 out = multiply(distance, cosine_latitude);
	clear_matrix(cells);
	cells[0] = multiply(outward, negate(sine_longitude));
	cells[1] = multiply(negate(sine_latitude), cosine_longitude);
	cells[2] = multiply(up, cosine_longitude);
	cells[3] = multiply(out, cosine_longitude);
	cells[4] = multiply(outward, cosine_longitude);
	cells[5] = multiply(negate(sine_latitude), sine_longitude);
	cells[6] = multiply(up, sine_longitude);
	cells[7] = multiply(out, sine_longitude);
	cells[9] = cosine_latitude;
	cells[10] = multiply(outward, sine_latitude);
	cells[11] = multiply(distance, sine_latitude);
}

static u64 minor(u64 first, u64 second, u64 third, u64 fourth) {
	return subtract(multiply(first, second), multiply(third, fourth));
}

/* One cell of an inverse: the first product less the second, plus the third, all of it negated where the
 * cofactor is, times one over the determinant. */
static u64 cofactor(int negated,
                    u64 reciprocal,
                    u64 first,
                    u64 first_minor,
                    u64 second,
                    u64 second_minor,
                    u64 third,
                    u64 third_minor) {
	u64 sum = add(subtract(multiply(first, first_minor), multiply(second, second_minor)), multiply(third, third_minor));
	return multiply(negated ? negate(sum) : sum, reciprocal);
}

/* call_RMTMatrix_Inverse: the inverse by cofactors. A matrix whose determinant is zero is given the identity
 * for an inverse. */
static void matrix_inverse(const u64* cells, u64* inverse) {
	u64 s0 = minor(cells[0], cells[5], cells[4], cells[1]);
	u64 s1 = minor(cells[0], cells[6], cells[4], cells[2]);
	u64 s2 = minor(cells[0], cells[7], cells[4], cells[3]);
	u64 s3 = minor(cells[1], cells[6], cells[5], cells[2]);
	u64 s4 = minor(cells[1], cells[7], cells[5], cells[3]);
	u64 s5 = minor(cells[2], cells[7], cells[6], cells[3]);
	u64 c5 = minor(cells[10], cells[15], cells[14], cells[11]);
	u64 c4 = minor(cells[9], cells[15], cells[13], cells[11]);
	u64 c3 = minor(cells[9], cells[14], cells[13], cells[10]);
	u64 c2 = minor(cells[8], cells[15], cells[12], cells[11]);
	u64 c1 = minor(cells[8], cells[14], cells[12], cells[10]);
	u64 c0 = minor(cells[8], cells[13], cells[12], cells[9]);
	u64 first_three = add(subtract(multiply(s0, c5), multiply(s1, c4)), multiply(s2, c3));
	u64 determinant = add(subtract(add(first_three, multiply(s3, c2)), multiply(s4, c1)), multiply(s5, c0));
	if (number_refused || is_zero(determinant)) {
		identity_matrix(inverse);
		return;
	}
	u64 reciprocal = divide(DOUBLE_ONE, determinant);
	inverse[0] = cofactor(0, reciprocal, cells[5], c5, cells[6], c4, cells[7], c3);
	inverse[1] = cofactor(1, reciprocal, cells[1], c5, cells[2], c4, cells[3], c3);
	inverse[2] = cofactor(0, reciprocal, cells[13], s5, cells[14], s4, cells[15], s3);
	inverse[3] = cofactor(1, reciprocal, cells[9], s5, cells[10], s4, cells[11], s3);
	inverse[4] = cofactor(1, reciprocal, cells[4], c5, cells[6], c2, cells[7], c1);
	inverse[5] = cofactor(0, reciprocal, cells[0], c5, cells[2], c2, cells[3], c1);
	inverse[6] = cofactor(1, reciprocal, cells[12], s5, cells[14], s2, cells[15], s1);
	inverse[7] = cofactor(0, reciprocal, cells[8], s5, cells[10], s2, cells[11], s1);
	inverse[8] = cofactor(0, reciprocal, cells[4], c4, cells[5], c2, cells[7], c0);
	inverse[9] = cofactor(1, reciprocal, cells[0], c4, cells[1], c2, cells[3], c0);
	inverse[10] = cofactor(0, reciprocal, cells[12], s4, cells[13], s2, cells[15], s0);
	inverse[11] = cofactor(1, reciprocal, cells[8], s4, cells[9], s2, cells[11], s0);
	inverse[12] = cofactor(1, reciprocal, cells[4], c3, cells[5], c1, cells[6], c0);
	inverse[13] = cofactor(0, reciprocal, cells[0], c3, cells[1], c1, cells[2], c0);
	inverse[14] = cofactor(1, reciprocal, cells[12], s3, cells[13], s1, cells[14], s0);
	inverse[15] = cofactor(0, reciprocal, cells[8], s3, cells[9], s1, cells[10], s0);
}

/* call_RMTMatrix_Relative, from its matrix on: the transform read back from a matrix. The rotation is taken with
 * the scale still in the matrix and the scale is the length of each column, so the transform kept is not in
 * general the one sent: a negative scale comes back positive. */
static void transform_of_matrix(const u64* cells, u64* transform) {
	u64 cell_00 = cells[0];
	u64 cell_01 = cells[1];
	u64 cell_02 = cells[2];
	u64 cell_10 = cells[4];
	u64 cell_11 = cells[5];
	u64 cell_12 = cells[6];
	u64 cell_20 = cells[8];
	u64 cell_21 = cells[9];
	u64 cell_22 = cells[10];
	u64 trace = add(add(cell_00, cell_11), cell_22);
	u64 x = 0;
	u64 y = 0;
	u64 z = 0;
	u64 w = 0;
	if (is_positive(trace)) {
		u64 step = divide(DOUBLE_ONE, multiply(square_root(add(trace, DOUBLE_ONE)), DOUBLE_TWO));
		x = multiply(subtract(cell_21, cell_12), step);
		y = multiply(subtract(cell_02, cell_20), step);
		z = multiply(subtract(cell_10, cell_01), step);
		w = divide(DOUBLE_ONE, multiply(step, DOUBLE_FOUR));
	} else if (is_greater(cell_00, cell_11) && is_greater(cell_00, cell_22)) {
		u64 step = multiply(DOUBLE_TWO, square_root(subtract(subtract(add(DOUBLE_ONE, cell_00), cell_11), cell_22)));
		x = divide(step, DOUBLE_FOUR);
		y = divide(add(cell_01, cell_10), step);
		z = divide(add(cell_02, cell_20), step);
		w = divide(subtract(cell_21, cell_12), step);
	} else if (is_greater(cell_11, cell_22)) {
		u64 step = multiply(DOUBLE_TWO, square_root(subtract(subtract(add(DOUBLE_ONE, cell_11), cell_00), cell_22)));
		x = divide(add(cell_01, cell_10), step);
		y = divide(step, DOUBLE_FOUR);
		z = divide(add(cell_12, cell_21), step);
		w = divide(subtract(cell_02, cell_20), step);
	} else {
		u64 step = multiply(DOUBLE_TWO, square_root(subtract(subtract(add(DOUBLE_ONE, cell_22), cell_00), cell_11)));
		x = divide(add(cell_02, cell_20), step);
		y = divide(add(cell_12, cell_21), step);
		z = divide(step, DOUBLE_FOUR);
		w = divide(subtract(cell_10, cell_01), step);
	}
	u64 length = square_root(add(squares(x, y, z), multiply(w, w)));
	transform[0] = cells[3];
	transform[1] = cells[7];
	transform[2] = cells[11];
	transform[3] = divide(x, length);
	transform[4] = divide(y, length);
	transform[5] = divide(z, length);
	transform[6] = divide(w, length);
	transform[7] = square_root(squares(cell_00, cell_10, cell_20));
	transform[8] = square_root(squares(cell_01, cell_11, cell_21));
	transform[9] = square_root(squares(cell_02, cell_12, cell_22));
}

/* The cosine and the sine of an angle given in degrees. */
static void cosine_and_sine(u64 degrees, u64* cosine, u64* sine) {
	u64 angle = multiply(degrees, DOUBLE_RADIANS_PER_DEGREE);
	*cosine = work_angle(CALL_COSINE, angle);
	*sine = work_angle(CALL_SINE, angle);
}

static const struct parameter COORDINATE_PARAMETERS[4] = { { "bCoord", KIND_TINY_INTEGER, 0 },
	                                                       { "dA", KIND_DOUBLE, 0 },
	                                                       { "dB", KIND_DOUBLE, 0 },
	                                                       { "dC", KIND_DOUBLE, 0 } };

/* What a placement leaves in an object's rows: the kind of its coordinates and the three of them as they were
 * sent, its matrix, the inverse, and the transform read back. */
struct placement {
	u64 coordinate;
	u64 coordinates[3];
	u64 cells[16];
	u64 inverse[16];
	u64 kept[10];
};

/* The matrix the kind of coordinates builds, its inverse, and the transform read back from the matrix, which
 * under a terrestrial parent is first multiplied by that parent's inverse. Only a transform with no coordinates
 * is composed with the parent's matrix: three coordinates of any kind are a place in the frame of the top
 * terrestrial object, whatever the parent. `transform` is the ten values sent and `coordinates` the four of
 * COORDINATE_PARAMETERS, all checked already.
 *
 * 0, with the request unusable, when a step is one the database refuses, or the parent has no matrix to
 * multiply by. */
static int place_terrestrial(u64 parent_class,
                             u64 parent_index,
                             const struct value* transform,
                             const struct value* coordinates,
                             struct placement* made) {
	u64 frame[16];
	u64 above_inverse[16];
	u64 relative[16];
	u64 sent[10];
	u64 cosine = 0;
	u64 sine = 0;
	int under_terrestrial = parent_class == CLASS_TERRESTRIAL && parent_index != 0;
	identity_matrix(frame);
	if (under_terrestrial) {
		if (!read_matrix(parent_index, "+", frame)) {
			request_unusable = 1;
			return 0;
		}
		/* An object made before the inverse was kept has no row of it: it is worked from the matrix. */
		if (!read_matrix(parent_index, "-", above_inverse)) {
			matrix_inverse(frame, above_inverse);
		}
	}
	made->coordinate = (u64)coordinates[0].integer;
	for (int part = 0; part < 3; part++) {
		made->coordinates[part] = made->coordinate == COORDINATE_NONE ? DOUBLE_ZERO : coordinates[1 + part].bits;
	}
	if (made->coordinate == COORDINATE_NONE) {
		for (int part = 0; part < 10; part++) {
			sent[part] = transform[part].bits;
		}
		matrix_of_transform(frame, sent, made->cells);
	} else if (made->coordinate == COORDINATE_CARTESIAN) {
		identity_matrix(made->cells);
		for (int part = 0; part < 3; part++) {
			made->cells[4 * part + 3] = made->coordinates[part];
		}
	} else if (made->coordinate == COORDINATE_CYLINDRICAL) {
		cosine_and_sine(made->coordinates[0], &cosine, &sine);
		matrix_of_cylindrical(cosine, sine, made->coordinates[1], made->coordinates[2], made->cells);
	} else {
		u64 cosine_longitude = 0;
		u64 sine_longitude = 0;
		cosine_and_sine(made->coordinates[0], &cosine, &sine);
		cosine_and_sine(made->coordinates[1], &cosine_longitude, &sine_longitude);
		matrix_of_geographic(cosine, sine, cosine_longitude, sine_longitude, made->coordinates[2], made->cells);
	}
	matrix_inverse(made->cells, made->inverse);
#ifdef MAP_GUEST_PLANT_IDENTITY_INVERSE
	/* The planted build: no inverse is worked, and every object keeps the identity for one. */
	identity_matrix(made->inverse);
#endif
	if (under_terrestrial) {
		matrix_product(above_inverse, made->cells, relative);
	} else {
		for (int place = 0; place < 16; place++) {
#ifdef MAP_GUEST_PLANT_EXCHANGED_CELLS
			/* The planted build: two cells are read into each other's place, as the stock text does. */
			relative[place] = made->cells[place == 10 ? 11 : place == 11 ? 10 : place];
#else
			relative[place] = made->cells[place];
#endif
		}
	}
	transform_of_matrix(relative, made->kept);
	if (number_refused) {
		request_unusable = 1;
		return 0;
	}
	return 1;
}

/* ---- terrestrial objects: the checks their procedures share ------------------------------------------------- */

static const struct parameter TERRESTRIAL_NAME_PARAMETER = { "Name_wsRMTObjectId", KIND_TEXT, 48 };
static const struct parameter TERRESTRIAL_PROPERTY_PARAMETERS[4] = {
	{ "Properties_bLockToGround", KIND_TINY_INTEGER, 0 },
	{ "Properties_bYouth", KIND_TINY_INTEGER, 0 },
	{ "Properties_bAdult", KIND_TINY_INTEGER, 0 },
	{ "Properties_bAvatar", KIND_TINY_INTEGER, 0 }
};

static void check_coordinate(const struct value* value, const char* name) {
	if (value->is_null) {
		add_error(21, name, " is NULL or NaN");
	}
}

/* An angle in degrees from -180 to 180. The latitude has that range too, as written. */
static void check_degrees(const struct value* value, const char* name) {
	if (value->is_null) {
		add_error(21, name, " is NULL or NaN");
	} else if (is_less(value->bits, DOUBLE_HALF_TURN | DOUBLE_SIGN) || is_greater(value->bits, DOUBLE_HALF_TURN)) {
		add_error(21, name, " is invalid");
	}
}

static void check_radius(const struct value* value) {
	if (value->is_null) {
		add_error(21, "dRadius", " is NULL or NaN");
	} else if (is_zero(value->bits)) {
		add_error(21, "dRadius", " is invalid");
	}
}

/* The validator the kind of coordinates picks. Only the kind with no coordinates looks at the transform. */
static void check_coordinates(const struct value* coordinates, const struct value* transform) {
	i64 coordinate = coordinates[0].is_null ? -1 : coordinates[0].integer;
	if (coordinate == COORDINATE_NONE) {
		check_transform(transform);
	} else if (coordinate == COORDINATE_CARTESIAN) {
		check_coordinate(&coordinates[1], "dX");
		check_coordinate(&coordinates[2], "dY");
		check_coordinate(&coordinates[3], "dZ");
	} else if (coordinate == COORDINATE_CYLINDRICAL) {
		check_degrees(&coordinates[1], "dTheta");
		check_coordinate(&coordinates[2], "dY");
		check_radius(&coordinates[3]);
	} else if (coordinate == COORDINATE_GEOGRAPHIC) {
		check_degrees(&coordinates[1], "dLatitude");
		check_degrees(&coordinates[2], "dLongitude");
		check_radius(&coordinates[3]);
	} else {
		add_error(99, "bCoord", " is invalid");
	}
}

/* With coordinates the ten transform values are checked by nothing, and one that is NULL is refused by the
 * database. 1 when all ten are there. */
static int transform_is_whole(const struct value* transform) {
	for (int part = 0; part < 10; part++) {
		if (transform[part].is_null) {
			request_unusable = 1;
			return 0;
		}
	}
	return 1;
}

/* The rule that ties a terrestrial object's type to its parent's, which the rules say: a celestial parent must
 * be a surface, and a terrestrial parent must not rank below the object. A root asks nothing. */
static void check_terrestrial_parent(u64 parent_class, u64 parent_index, const struct value* type) {
	if (parent_class != CLASS_CELESTIAL && parent_class != CLASS_TERRESTRIAL) {
		return;
	}
	add_type_violations(parent_class,
	                    parent_index,
	                    CLASS_TERRESTRIAL,
	                    type[0].is_null ? TYPE_NOT_GIVEN : (u64)type[0].integer,
	                    type[1].is_null ? TYPE_NOT_GIVEN : (u64)type[1].integer);
}

static void check_terrestrial_properties(const struct value* properties) {
	for (int part = 0; part < 4; part++) {
		check_flag(&properties[part], TERRESTRIAL_PROPERTY_PARAMETERS[part].name);
	}
}

/* ---- terrestrial objects: reads -------------------------------------------------------------------------- */

static void put_terrestrial_search_columns(u64 index, const struct terrestrial_row* row) {
	struct search_columns columns = {
		CLASS_TERRESTRIAL,    index,     row->parent_class, row->parent_index, row->flags,   row->event_count,
		"Name_wsRMTObjectId", row->name, row->name_length,  row->type,         row->subtype, row->fiction
	};
	put_search_columns(&columns);
}

/* One object a terrestrial search found, with what it is put in order by. An object whose matrix has no origin
 * to measure to has no distance: the database's NULL, which it puts first. */
struct terrestrial_found {
	u64 index;
	int has_distance;
	u64 distance;
	u64 factor;
	u64 order; /* the factor times the distance */
	struct terrestrial_row row;
};

static struct terrestrial_found terrestrial_search_found[SEARCH_LIMIT + 1];
static u64 terrestrial_found_count;

/* 1 when the first object goes before the second: one with no distance first, then by rising factor times
 * distance, then by name, then by index. */
static int terrestrial_found_before(const struct terrestrial_found* first, const struct terrestrial_found* second) {
	if (first->has_distance != second->has_distance) {
		return !first->has_distance;
	}
	if (first->has_distance) {
		if (is_less(first->order, second->order)) {
			return 1;
		}
		if (is_greater(first->order, second->order)) {
			return 0;
		}
	}
	int first_at_most =
	    folded_at_most(first->row.name, first->row.name_length, second->row.name, second->row.name_length);
	int second_at_most =
	    folded_at_most(second->row.name, second->row.name_length, first->row.name, first->row.name_length);
	if (first_at_most != second_at_most) {
		return first_at_most;
	}
	return first->index < second->index;
}

/* Keeps the object among the first ten found, in their order. `terrestrial_search_found[terrestrial_found_count]`
 * holds it on entry. */
static void keep_terrestrial_found(void) {
	u64 place = terrestrial_found_count;
	while (place > 0 &&
	       terrestrial_found_before(&terrestrial_search_found[place], &terrestrial_search_found[place - 1])) {
		struct terrestrial_found moved = terrestrial_search_found[place];
		terrestrial_search_found[place] = terrestrial_search_found[place - 1];
		terrestrial_search_found[place - 1] = moved;
		place--;
	}
	if (terrestrial_found_count < SEARCH_LIMIT) {
		terrestrial_found_count++;
	}
}

/* ArcLength: the length along the search's sphere from a point on it to the place where the line from the centre
 * through a second point meets it: twice the radius times the arcsine of half the chord over the radius. 0 when
 * there is none, the database's NULL: the chord comes out longer than the diameter. A second point that is the
 * centre has nowhere to be put on the sphere: the measure divides by zero, which the database refuses. */
static int arc_length(const u64* start, const u64* finish, u64* distance) {
	u64 length = square_root(squares(finish[0], finish[1], finish[2]));
	if (!number_refused && is_zero(length)) {
		number_refused = 1;
	}
	if (number_refused) {
		return 0;
	}
	u64 normal = divide(DOUBLE_SEARCH_RADIUS, length);
	u64 across = subtract(multiply(finish[0], normal), start[0]);
	u64 along = subtract(multiply(finish[1], normal), start[1]);
	u64 up = subtract(multiply(finish[2], normal), start[2]);
	u64 diameter = multiply(DOUBLE_TWO, DOUBLE_SEARCH_RADIUS);
	u64 ratio = divide(square_root(squares(across, along, up)), diameter);
	if (number_refused || is_greater(ratio, DOUBLE_ONE)) {
		return 0;
	}
	*distance = multiply(diameter, work_angle(CALL_ARCSINE, ratio));
	return !number_refused;
}

/* search_RMTObject, as it was meant (design/stock/terrestrial.md 12, search.md): the terrestrial objects under
 * the object named whose name starts with the text and whose type is above the object's and at most a
 * community's, or a parcel's; the first ten by their factor times their distance and then by name; and then the
 * terrestrial objects above each of them. No persona and no right is needed.
 *
 * The distance is along a sphere of the one radius, from the three coordinates put on it to the origin of the
 * object's matrix put on it. With no coordinates, three zeros, or one that is NULL, there is nowhere to measure
 * from, and every object is given the radius itself for a distance.
 *
 * The objects under the one named are reached through the child rows, so nothing outside it is read. */
static void terrestrial_search(void) {
	static const struct parameter parameters[5] = { { "twRMTObjectIx", KIND_BIG_INTEGER, 0 },
		                                            { "dX", KIND_DOUBLE, 0 },
		                                            { "dY", KIND_DOUBLE, 0 },
		                                            { "dZ", KIND_DOUBLE, 0 },
		                                            { "sText", KIND_TEXT, 48 } };
	static struct terrestrial_row top;
	struct value values[5];
	convert_all(parameters, 5, values);
	if (request_unusable) {
		return;
	}
	/* How far the coordinates reach is worked before anything is looked at, so a square that is not finite
	 * refuses every call. */
	int given = !values[1].is_null && !values[2].is_null && !values[3].is_null;
	u64 reach = given ? square_root(squares(values[1].bits, values[2].bits, values[3].bits)) : DOUBLE_ZERO;
	if (number_refused) {
		request_unusable = 1;
		return;
	}
	if (values[0].is_null || values[0].integer <= 0 || !read_terrestrial((u64)values[0].integer, &top)) {
		add_error(1, "twRMTObjectIx", " is invalid");
		return;
	}
	if (!cut_search_pattern(&values[4])) {
		answer_nothing_found();
		return;
	}
	/* The place measured from: the coordinates put on the sphere, when they reach anywhere. */
	int has_start = given && is_positive(reach);
	u64 start[3] = { DOUBLE_ZERO, DOUBLE_ZERO, DOUBLE_ZERO };
	if (has_start) {
		u64 normal = divide(DOUBLE_SEARCH_RADIUS, reach);
		for (int part = 0; part < 3; part++) {
			start[part] = multiply(values[1 + part].bits, normal);
		}
	}

	terrestrial_found_count = 0;
	wait_for((u64)values[0].integer);
	while (waiting_count > 0 && !action_failed && !number_refused) {
		u64 above = take_waiting(0, CLASS_TERRESTRIAL, CLASS_TERRESTRIAL, 0);
		list_children(CLASS_TERRESTRIAL, above, CLASS_TERRESTRIAL);
		if (above == (u64)values[0].integer) {
			continue;
		}
		struct terrestrial_found* candidate = &terrestrial_search_found[terrestrial_found_count];
		candidate->index = above;
		if (!read_terrestrial(above, &candidate->row)) {
			action_failed = 1;
			return;
		}
		u64 type = candidate->row.type;
		if (!((type > top.type && type <= TERRESTRIAL_COMMUNITY) || type == TERRESTRIAL_PARCEL) ||
		    !like_matches(search_parts, search_part_count, candidate->row.name, candidate->row.name_length)) {
			continue;
		}
		/* Two to the power of twice the type less seven, made from its bits. */
		candidate->factor = (u64)(1023 + 2 * ((i64)type - 7)) << 52;
		candidate->has_distance = 1;
		candidate->distance = DOUBLE_SEARCH_RADIUS;
		if (has_start) {
			u64 cells[16];
			if (!read_matrix(above, "+", cells)) {
				action_failed = 1;
				return;
			}
			u64 origin[3] = { cells[3], cells[7], cells[11] };
			candidate->has_distance = arc_length(start, origin, &candidate->distance);
		}
		candidate->order = candidate->has_distance ? multiply(candidate->factor, candidate->distance) : DOUBLE_ZERO;
		if (!number_refused) {
			keep_terrestrial_found();
		}
	}
	if (number_refused) {
		request_unusable = 1;
	}
	if (action_failed || request_unusable) {
		return;
	}
	open_record_set();
	for (u64 place = 0; place < terrestrial_found_count; place++) {
		const struct terrestrial_found* found = &terrestrial_search_found[place];
		put_terrestrial_search_columns(found->index, &found->row);
		put(&body, ",\"nOrder\":");
		put_unsigned(&body, place);
		put(&body, ",\"dFactor\":");
		put_double(&body, found->factor);
		put(&body, ",\"dDistance\":");
		if (found->has_distance) {
			put_double(&body, found->distance);
		} else {
			put(&body, "null");
		}
		put(&body, "}");
	}
	close_record_set();
	open_record_set();
	for (u64 place = 0; place < terrestrial_found_count && !action_failed; place++) {
		static struct terrestrial_row ancestor;
		u64 parent_class = terrestrial_search_found[place].row.parent_class;
		u64 parent_index = terrestrial_search_found[place].row.parent_index;
		u64 number = 1;
		while (parent_class == CLASS_TERRESTRIAL && read_terrestrial(parent_index, &ancestor)) {
			/* A terrestrial object is never moved, so the way up ends; the bound is against a damaged map. */
			if (number > MAXIMUM_WAITING) {
				action_failed = 1;
				return;
			}
			put_terrestrial_search_columns(parent_index, &ancestor);
			put(&body, ",\"nOrder\":");
			put_unsigned(&body, place);
			put(&body, ",\"nAncestor\":");
			put_unsigned(&body, number++);
			put(&body, "}");
			parent_class = ancestor.parent_class;
			parent_index = ancestor.parent_index;
		}
	}
	close_record_set();
}

/* ---- terrestrial objects: the attribute setters ------------------------------------------------------------- */

static struct terrestrial_row grounded;
static u64 grounded_index;

/* The head every set_RMTObject_<Attribute> shares: the parameters, then call_RMTObject_Validate. 1 when the
 * object is in `grounded` and may be written. `values[0]` is the object's index. */
static int begin_terrestrial_setter(const struct parameter* parameters, int count, struct value* values) {
	convert_all(&TERRESTRIAL_INDEX_PARAMETER, 1, &values[0]);
	convert_all(parameters, count, &values[1]);
	if (request_unusable || writer_refused(CLASS_TERRESTRIAL, values[0].integer, "twRMTObjectIx")) {
		return 0;
	}
	grounded_index = (u64)values[0].integer;
	return read_terrestrial(grounded_index, &grounded);
}

/* The tail they share: the count advances, the row is written, and one event is begun, whose members the
 * caller writes. */
static struct text end_terrestrial_setter(const char* type) {
	u64 event_count = grounded.event_count++;
	write_terrestrial(grounded_index, &grounded);
	return begin_change_event(type, CLASS_TERRESTRIAL, grounded_index, event_count);
}

/* set_RMTObject_Name */
static void terrestrial_name(void) {
	struct value values[2];
	if (!begin_terrestrial_setter(&TERRESTRIAL_NAME_PARAMETER, 1, values)) {
		return;
	}
	if (values[1].is_null) {
		add_error(21, "Name_wsRMTObjectId", " is NULL");
		return;
	}
	grounded.name_length = store_text(grounded.name, &values[1]);
	struct text event = end_terrestrial_setter("NAME");
	put(&event, "\"wsName\":");
	put_string(&event, grounded.name, grounded.name_length);
	push_change_event(&event);
}

/* set_RMTObject_Type. The new type is held to the object's own parent. What is under the object is not looked
 * at. */
static void terrestrial_type(void) {
	struct value values[4];
	if (!begin_terrestrial_setter(TYPE_PARAMETERS, 3, values)) {
		return;
	}
	const struct value* type = &values[1];
	if (type[0].is_null) {
		add_error(21, "Type_bType", " is NULL");
	}
	if (type[1].is_null) {
		add_error(21, "Type_bSubtype", " is NULL");
	} else if ((type[1].integer == SUBTYPE_ATTACHMENT) != (grounded.subtype == SUBTYPE_ATTACHMENT)) {
		add_error(21, "Type_bSubtype", " can't change to or from 255");
	}
	check_flag(&type[2], "Type_bFiction");
	check_terrestrial_parent(grounded.parent_class, grounded.parent_index, type);
	if (error_count != 0 || action_failed) {
		return;
	}
	write_object_facts(0,
	                   CLASS_TERRESTRIAL,
	                   grounded_index,
	                   grounded.parent_class,
	                   grounded.parent_index,
	                   grounded.type,
	                   grounded.subtype);
	grounded.type = (u64)type[0].integer;
	grounded.subtype = (u64)type[1].integer;
	grounded.fiction = (u64)type[2].integer;
	write_object_facts(1,
	                   CLASS_TERRESTRIAL,
	                   grounded_index,
	                   grounded.parent_class,
	                   grounded.parent_index,
	                   grounded.type,
	                   grounded.subtype);
	struct text event = end_terrestrial_setter("TYPE");
	put_placed_type_members(&event, grounded.type, grounded.subtype, grounded.fiction);
	push_change_event(&event);
}

/* set_RMTObject_Owner: as a physical object's. */
static void terrestrial_owner(void) {
	struct value values[2];
	if (!begin_terrestrial_setter(&OWNER_PARAMETER, 1, values)) {
		return;
	}
	check_owner(&values[1]);
	if (error_count != 0) {
		return;
	}
	grounded.owner = values[1].integer;
	write_terrestrial(grounded_index, &grounded);
}

/* set_RMTObject_Resource. The event's form follows the subtype the object has. */
static void terrestrial_resource(void) {
	struct value values[4];
	if (!begin_terrestrial_setter(RESOURCE_PARAMETERS, 3, values)) {
		return;
	}
	check_resource(&values[1]);
	if (error_count != 0) {
		return;
	}
	grounded.resource = values[1].integer;
	grounded.resource_name_length = store_text(grounded.resource_name, &values[2]);
	grounded.reference_length = store_text(grounded.reference, &values[3]);
	struct text event = end_terrestrial_setter("RESOURCE");
	put_resource_members(&event,
	                     grounded.subtype,
	                     grounded.resource,
	                     grounded.resource_name,
	                     grounded.resource_name_length,
	                     grounded.reference,
	                     grounded.reference_length);
	push_change_event(&event);
}

/* set_RMTObject_Bound */
static void terrestrial_bound(void) {
	struct value values[4];
	if (!begin_terrestrial_setter(BOUND_PARAMETERS, 3, values)) {
		return;
	}
	check_bound(&values[1]);
	if (error_count != 0) {
		return;
	}
	for (int part = 0; part < 3; part++) {
		grounded.bound[part] = values[1 + part].bits;
	}
	struct text event = end_terrestrial_setter("BOUND");
	put(&event, "\"dd3Bound\":");
	put_list(&event, grounded.bound, 3);
	push_change_event(&event);
}

static void put_terrestrial_property_members(struct text* out, const u64* properties) {
	put(out, "\"bLockToGround\":");
	put_unsigned(out, properties[0]);
	put(out, ",\"bYouth\":");
	put_unsigned(out, properties[1]);
	put(out, ",\"bAdult\":");
	put_unsigned(out, properties[2]);
	put(out, ",\"bAvatar\":");
	put_unsigned(out, properties[3]);
}

/* set_RMTObject_Properties: four flags, each 0 or 1. */
static void terrestrial_properties(void) {
	struct value values[5];
	if (!begin_terrestrial_setter(TERRESTRIAL_PROPERTY_PARAMETERS, 4, values)) {
		return;
	}
	check_terrestrial_properties(&values[1]);
	if (error_count != 0) {
		return;
	}
	for (int part = 0; part < 4; part++) {
		grounded.properties[part] = (u64)values[1 + part].integer;
	}
	struct text event = end_terrestrial_setter("PROPERTIES");
	put_terrestrial_property_members(&event, grounded.properties);
	push_change_event(&event);
}

/* set_RMTObject_Transform: the validator the kind of coordinates picks, then the count, the event with the
 * transform as sent, the object's matrix built anew for its own parent, and the row left with the transform read
 * back from it. What is under the object keeps its matrix and its transform: nothing moves with it. */
static void terrestrial_transform(void) {
	struct value values[15];
	static struct placement placed_anew;
	convert_all(&TERRESTRIAL_INDEX_PARAMETER, 1, &values[0]);
	convert_all(TRANSFORM_PARAMETERS, 10, &values[1]);
	convert_all(COORDINATE_PARAMETERS, 4, &values[11]);
	if (request_unusable || writer_refused(CLASS_TERRESTRIAL, values[0].integer, "twRMTObjectIx")) {
		return;
	}
	grounded_index = (u64)values[0].integer;
	if (!read_terrestrial(grounded_index, &grounded)) {
		action_failed = 1;
		return;
	}
	check_coordinates(&values[11], &values[1]);
	if (error_count != 0 || !transform_is_whole(&values[1]) ||
	    !place_terrestrial(grounded.parent_class, grounded.parent_index, &values[1], &values[11], &placed_anew)) {
		return;
	}
	for (int part = 0; part < 10; part++) {
		grounded.transform[part] = values[1 + part].bits;
	}
	u64 event_count = grounded.event_count++;
	struct text event = begin_change_event("TRANSFORM", CLASS_TERRESTRIAL, grounded_index, event_count);
	put_transform_members(&event, grounded.transform);
	push_change_event(&event);
	for (int part = 0; part < 10; part++) {
		grounded.transform[part] = placed_anew.kept[part];
	}
	write_terrestrial(grounded_index, &grounded);
#ifdef MAP_GUEST_PLANT_STALE_INVERSE
	/* The planted build: a transform writes the new matrix and leaves the inverse of the old one. */
	if (!read_matrix(grounded_index, "-", placed_anew.inverse)) {
		identity_matrix(placed_anew.inverse);
	}
#endif
	write_geometry(
	    grounded_index, placed_anew.coordinate, placed_anew.coordinates, placed_anew.cells, placed_anew.inverse);
}

/* ---- terrestrial objects: open and close --------------------------------------------------------------------- */

/* The values of a new terrestrial object, in the order every open action sends them, after the parent's index. */
enum {
	TERRESTRIAL_OPEN_NAME = 1,
	TERRESTRIAL_OPEN_TYPE = 2,
	TERRESTRIAL_OPEN_OWNER = 5,
	TERRESTRIAL_OPEN_RESOURCE = 6,
	TERRESTRIAL_OPEN_TRANSFORM = 9,
	TERRESTRIAL_OPEN_BOUND = 19,
	TERRESTRIAL_OPEN_PROPERTIES = 22,
	TERRESTRIAL_OPEN_COORDINATE = 26,
	TERRESTRIAL_OPEN_COUNT = 30
};

/* set_RMRoot_RMTObject_Open, set_RMCObject_RMTObject_Open and set_RMTObject_RMTObject_Open. All validators run
 * and their errors accumulate; the kind of coordinates picks the last. The open event carries the transform as
 * sent; the row then keeps the transform read back from its matrix. */
static void open_terrestrial(u64 parent_class, const struct parameter* parent_parameter) {
	struct value values[TERRESTRIAL_OPEN_COUNT];
	static struct placement placed_new;
	convert_all(parent_parameter, 1, &values[0]);
	convert_all(&TERRESTRIAL_NAME_PARAMETER, 1, &values[TERRESTRIAL_OPEN_NAME]);
	convert_all(TYPE_PARAMETERS, 3, &values[TERRESTRIAL_OPEN_TYPE]);
	convert_all(&OWNER_PARAMETER, 1, &values[TERRESTRIAL_OPEN_OWNER]);
	convert_all(RESOURCE_PARAMETERS, 3, &values[TERRESTRIAL_OPEN_RESOURCE]);
	convert_all(TRANSFORM_PARAMETERS, 10, &values[TERRESTRIAL_OPEN_TRANSFORM]);
	convert_all(BOUND_PARAMETERS, 3, &values[TERRESTRIAL_OPEN_BOUND]);
	convert_all(TERRESTRIAL_PROPERTY_PARAMETERS, 4, &values[TERRESTRIAL_OPEN_PROPERTIES]);
	convert_all(COORDINATE_PARAMETERS, 4, &values[TERRESTRIAL_OPEN_COORDINATE]);
	if (request_unusable || writer_refused(parent_class, values[0].integer, parent_parameter->name)) {
		return;
	}
	u64 parent_index = (u64)values[0].integer;
	const struct value* type = &values[TERRESTRIAL_OPEN_TYPE];
	if (values[TERRESTRIAL_OPEN_NAME].is_null) {
		add_error(21, "Name_wsRMTObjectId", " is NULL");
	}
	if (type[0].is_null) {
		add_error(21, "Type_bType", " is NULL");
	}
	if (type[1].is_null) {
		add_error(21, "Type_bSubtype", " is NULL");
	}
	check_flag(&type[2], "Type_bFiction");
	check_terrestrial_parent(parent_class, parent_index, type);
	check_owner(&values[TERRESTRIAL_OPEN_OWNER]);
	check_resource(&values[TERRESTRIAL_OPEN_RESOURCE]);
	check_bound(&values[TERRESTRIAL_OPEN_BOUND]);
	check_terrestrial_properties(&values[TERRESTRIAL_OPEN_PROPERTIES]);
	check_coordinates(&values[TERRESTRIAL_OPEN_COORDINATE], &values[TERRESTRIAL_OPEN_TRANSFORM]);
	if (error_count != 0 || action_failed || !transform_is_whole(&values[TERRESTRIAL_OPEN_TRANSFORM]) ||
	    !place_terrestrial(parent_class,
	                       parent_index,
	                       &values[TERRESTRIAL_OPEN_TRANSFORM],
	                       &values[TERRESTRIAL_OPEN_COORDINATE],
	                       &placed_new)) {
		return;
	}
	u64 event_count = 0;
	if (!advance(parent_class, parent_index, &event_count)) {
		add_error(-1, "Failed to insert RMTObject", "");
		return;
	}
	u64 opened = take_counter("next", CLASS_TERRESTRIAL, 2, index_base());
	static struct terrestrial_row row;
	row.parent_class = parent_class;
	row.parent_index = parent_index;
	row.event_count = 0;
	row.flags = FLAG_FULL;
	row.name_length = store_text(row.name, &values[TERRESTRIAL_OPEN_NAME]);
	row.type = (u64)type[0].integer;
	row.subtype = (u64)type[1].integer;
	row.fiction = (u64)type[2].integer;
	row.owner = values[TERRESTRIAL_OPEN_OWNER].integer;
	row.resource = values[TERRESTRIAL_OPEN_RESOURCE].integer;
	row.resource_name_length = store_text(row.resource_name, &values[TERRESTRIAL_OPEN_RESOURCE + 1]);
	row.reference_length = store_text(row.reference, &values[TERRESTRIAL_OPEN_RESOURCE + 2]);
	for (int part = 0; part < 10; part++) {
		row.transform[part] = values[TERRESTRIAL_OPEN_TRANSFORM + part].bits;
	}
	for (int part = 0; part < 3; part++) {
		row.bound[part] = values[TERRESTRIAL_OPEN_BOUND + part].bits;
	}
	for (int part = 0; part < 4; part++) {
		row.properties[part] = (u64)values[TERRESTRIAL_OPEN_PROPERTIES + part].integer;
	}
	struct text event = begin_child_event(
	    "RMTOBJECT_OPEN", parent_class, parent_index, CLASS_TERRESTRIAL, opened, FLAG_OPEN, event_count);
	put_terrestrial_members(&event, &row);
	push_event(&event);
	for (int part = 0; part < 10; part++) {
		row.transform[part] = placed_new.kept[part];
	}
	write_terrestrial(opened, &row);
	write_geometry(opened, placed_new.coordinate, placed_new.coordinates, placed_new.cells, placed_new.inverse);
	write_child(1, parent_class, parent_index, CLASS_TERRESTRIAL, opened);
	write_object_facts(1, CLASS_TERRESTRIAL, opened, parent_class, parent_index, row.type, row.subtype);
	answer_opened("twRMTObjectIx", opened);
}

/* set_RMRoot_RMTObject_Close, set_RMCObject_RMTObject_Close and set_RMTObject_RMTObject_Close. As with every
 * close, nothing checks that the closed object is a child of the object the action names, or that it is not that
 * object itself. The terrestrial objects under it go with it, and every physical object under any of them. */
static void close_terrestrial(u64 parent_class, const struct parameter* parent_parameter) {
	static const struct parameter parameters[2] = { { "twRMTObjectIx_Close", KIND_BIG_INTEGER, 0 },
		                                            { "bDeleteAll", KIND_TINY_INTEGER, 0 } };
	struct value values[3];
	convert_all(parent_parameter, 1, &values[0]);
	convert_all(parameters, 2, &values[1]);
	if (request_unusable || writer_refused(parent_class, values[0].integer, parent_parameter->name)) {
		return;
	}
	u64 parent_index = (u64)values[0].integer;
	i64 closed = values[1].integer;
	if (closed <= 0) {
		add_error(5, "twRMTObjectIx_Close", " is invalid");
		return;
	}
	if (values[2].integer == 0 && count_terrestrial_children((u64)closed) != 0) {
		add_error(6, "twRMTObjectIx_Close", " is not empty");
		return;
	}
	u64 event_count = 0;
	if (action_failed || !object_exists(CLASS_TERRESTRIAL, closed) ||
	    !advance(parent_class, parent_index, &event_count)) {
		add_error(-1, "Failed to delete RMTObject", "");
		return;
	}
	delete_terrestrial_subtree((u64)closed);
	if (request_unusable) {
		return;
	}
	struct text event = begin_child_event(
	    "RMTOBJECT_CLOSE", parent_class, parent_index, CLASS_TERRESTRIAL, (u64)closed, FLAG_CLOSE, event_count);
	push_event(&event);
}

/* The root a new stock database holds: named Root, owned by persona 1, the one administrator. Its parent is
 * class 0, index 0, as the vendor's schema page has it. Writes nothing when the root is already there. */
static void seed(void) {
	static struct root_row root;
	/* The root's index is 1 unless the request names another, as a map over an upstream origin does. */
	u64 seeded = 1;
	struct value named;
	if (convert(&ROOT_INDEX_PARAMETER, &named) && !named.is_null && named.integer > 0) {
		seeded = (u64)named.integer;
	}
	if (read_root(seeded, &root) || action_failed) {
		return;
	}
	root.parent_class = 0;
	root.parent_index = 0;
	root.event_count = 0;
	root.flags = FLAG_FULL;
	root.owner = 1;
	root.name_length = 4;
	memcpy(root.name, "Root", 4);
	write_root(seeded, &root);
	char name[32];
	u64 name_length = object_name(name, CLASS_ROOT, seeded);
	write_number_fact(1, "msf_class", name, name_length, CLASS_ROOT);
	write_fact(1, "msf_admin", "00000000000000000001", 20, "yes", 3);
}

/* ---- the entry ---------------------------------------------------------------------------------------------- */

static void finish(struct text* out) {
	if (bare_answer != 0) {
		put(out, bare_answer);
	} else if (layout_unknown) {
		put(out,
		    "{\"nResult\":-2,\"aResultSet\":[[{\"dwError\":100,\"sError\":\""
		    "A stored row has a layout this map does not know\"}]]}");
	} else if (request_unusable || action_failed || body.overflowed) {
		put(out, "{\"nResult\":-1,\"aResultSet\":[]}");
	} else if (error_count != 0) {
		put(out, "{\"nResult\":");
		put_signed(out, -1 - (i64)error_count);
		put(out, ",\"aResultSet\":[[");
		for (u64 index = 0; index < error_count; index++) {
			put(out, index == 0 ? "{\"dwError\":" : ",{\"dwError\":");
			put_signed(out, errors[index].code);
			put(out, ",\"sError\":\"");
			put_inside_string(out, errors[index].subject, errors[index].subject_length);
			put_inside_string(out, errors[index].rest, length_of(errors[index].rest));
			put(out, "\"}");
		}
		put(out, "]]}");
	} else {
		put(out, "{\"nResult\":0,\"aResultSet\":[");
		put_bytes(out, body.bytes, body.length);
		put(out, "]}");
	}
	if (out->overflowed) {
		out->length = 0;
		out->overflowed = 0;
		put(out, "{\"nResult\":-1,\"aResultSet\":[]}");
	}
}

void _start(const u8* input, u64 input_length, char* output, u64 output_capacity) {
	struct text out = { output, output_capacity, 0, 0 };
	if (!parse_request(input, input_length)) {
		request_unusable = 1;
	} else if (same_text(request_action, request_action_length, "RMRoot:update")) {
		root_update();
	} else if (same_text(request_action, request_action_length, "RMRoot:name")) {
		root_name();
	} else if (same_text(request_action, request_action_length, "RMRoot:owner")) {
		root_owner();
	} else if (same_text(request_action, request_action_length, "RMRoot:rmpobject_open")) {
		open_physical(CLASS_ROOT, &ROOT_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMRoot:rmpobject_close")) {
		close_physical(CLASS_ROOT, &ROOT_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMPObject:update")) {
		physical_update();
	} else if (same_text(request_action, request_action_length, "RMPObject:info")) {
		/* The stock service reads a file its settings do not name, and never the database. */
		bare_answer = "{\"nResult\":-2}";
	} else if (same_text(request_action, request_action_length, "RMPObject:bound")) {
		physical_bound();
	} else if (same_text(request_action, request_action_length, "RMPObject:name")) {
		physical_name();
	} else if (same_text(request_action, request_action_length, "RMPObject:owner")) {
		physical_owner();
	} else if (same_text(request_action, request_action_length, "RMPObject:resource")) {
		physical_resource();
	} else if (same_text(request_action, request_action_length, "RMPObject:rmpobject_close")) {
		close_physical(CLASS_PHYSICAL, &PHYSICAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMPObject:rmpobject_open")) {
		open_physical(CLASS_PHYSICAL, &PHYSICAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMPObject:parent")) {
		physical_parent();
	} else if (same_text(request_action, request_action_length, "RMPObject:transform")) {
		physical_transform();
	} else if (same_text(request_action, request_action_length, "RMPObject:type")) {
		physical_type();
	} else if (same_text(request_action, request_action_length, "RMRoot:rmcobject_open")) {
		open_celestial(CLASS_ROOT, &ROOT_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMRoot:rmcobject_close")) {
		close_celestial(CLASS_ROOT, &ROOT_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMCObject:update")) {
		celestial_update();
	} else if (same_text(request_action, request_action_length, "RMCObject:search")) {
		celestial_search();
	} else if (same_text(request_action, request_action_length, "RMCObject:info")) {
		/* As RMPObject:info. */
		bare_answer = "{\"nResult\":-2}";
	} else if (same_text(request_action, request_action_length, "RMCObject:bound")) {
		celestial_bound();
	} else if (same_text(request_action, request_action_length, "RMCObject:name")) {
		celestial_name();
	} else if (same_text(request_action, request_action_length, "RMCObject:orbit")) {
		celestial_orbit();
	} else if (same_text(request_action, request_action_length, "RMCObject:owner")) {
		celestial_owner();
	} else if (same_text(request_action, request_action_length, "RMCObject:properties")) {
		celestial_properties();
	} else if (same_text(request_action, request_action_length, "RMCObject:resource")) {
		celestial_resource();
	} else if (same_text(request_action, request_action_length, "RMCObject:rmcobject_close")) {
		close_celestial(CLASS_CELESTIAL, &CELESTIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMCObject:rmcobject_open")) {
		open_celestial(CLASS_CELESTIAL, &CELESTIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMCObject:rmtobject_close")) {
		close_terrestrial(CLASS_CELESTIAL, &CELESTIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMCObject:rmtobject_open")) {
		open_terrestrial(CLASS_CELESTIAL, &CELESTIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMCObject:position")) {
		celestial_position();
	} else if (same_text(request_action, request_action_length, "RMCObject:precession")) {
		celestial_precession();
	} else if (same_text(request_action, request_action_length, "RMCObject:ring")) {
		celestial_ring();
	} else if (same_text(request_action, request_action_length, "RMCObject:rotation")) {
		celestial_rotation();
	} else if (same_text(request_action, request_action_length, "RMCObject:scale")) {
		celestial_scale();
	} else if (same_text(request_action, request_action_length, "RMCObject:spin")) {
		celestial_spin();
	} else if (same_text(request_action, request_action_length, "RMCObject:type")) {
		celestial_type();
	} else if (same_text(request_action, request_action_length, "RMRoot:rmtobject_open")) {
		open_terrestrial(CLASS_ROOT, &ROOT_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMRoot:rmtobject_close")) {
		close_terrestrial(CLASS_ROOT, &ROOT_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMTObject:update")) {
		terrestrial_update();
	} else if (same_text(request_action, request_action_length, "RMTObject:search")) {
		terrestrial_search();
	} else if (same_text(request_action, request_action_length, "RMTObject:info")) {
		/* As RMPObject:info. */
		bare_answer = "{\"nResult\":-2}";
	} else if (same_text(request_action, request_action_length, "RMTObject:bound")) {
		terrestrial_bound();
	} else if (same_text(request_action, request_action_length, "RMTObject:name")) {
		terrestrial_name();
	} else if (same_text(request_action, request_action_length, "RMTObject:owner")) {
		terrestrial_owner();
	} else if (same_text(request_action, request_action_length, "RMTObject:properties")) {
		terrestrial_properties();
	} else if (same_text(request_action, request_action_length, "RMTObject:resource")) {
		terrestrial_resource();
	} else if (same_text(request_action, request_action_length, "RMTObject:rmpobject_close")) {
		close_physical(CLASS_TERRESTRIAL, &TERRESTRIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMTObject:rmpobject_open")) {
		open_physical(CLASS_TERRESTRIAL, &TERRESTRIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMTObject:rmtobject_close")) {
		close_terrestrial(CLASS_TERRESTRIAL, &TERRESTRIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMTObject:rmtobject_open")) {
		open_terrestrial(CLASS_TERRESTRIAL, &TERRESTRIAL_INDEX_PARAMETER);
	} else if (same_text(request_action, request_action_length, "RMTObject:transform")) {
		terrestrial_transform();
	} else if (same_text(request_action, request_action_length, "RMTObject:type")) {
		terrestrial_type();
	} else if (same_text(request_action, request_action_length, "msf:celestial_update")) {
		celestial_update();
	} else if (same_text(request_action, request_action_length, "msf:terrestrial_update")) {
		terrestrial_update();
	} else if (same_text(request_action, request_action_length, "msf:seed")) {
		seed();
	} else {
		/* What the stock service answers an event it has no handler for. */
		bare_answer = "{\"nResult\":-1}";
	}
	finish(&out);
	/* The second argument tells the host whether what was written may be kept: only a clean success, or a
	 * refusal that wrote nothing but the index it used. */
	int keep = (bare_answer == 0 && !request_unusable && !action_failed && !body.overflowed && error_count == 0) ||
	           (index_used && !action_failed);
	host_call(CALL_EXIT, (i64)out.length, keep, 0, 0, 0);
	for (;;) {
	}
}
