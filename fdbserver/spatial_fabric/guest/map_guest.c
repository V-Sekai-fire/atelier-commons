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
 * run once per action by map_host.h. The shape is the stock map's version-003 (design/stock/physical.md and
 * root.md), and the behaviour is the Lean model's (lean/MapProcedures.lean), action for action: the same
 * checks in the same order with the same numbers and messages, the same object text, the same events.
 *
 * What the map allows is not decided here. Who may write, and which types may sit under which, are asked
 * of the rules (map_rules.h) through the query call. A query that comes back incomplete fails the action:
 * no answer from a search that was cut short is not a "no".
 *
 * Actions: the eleven RMPObject actions, RMRoot:update, :name, :owner, :rmpobject_open and :rmpobject_close,
 * and three of the host's own that no socket can ask: msf:seed, which writes the root a new stock database
 * holds, and msf:celestial_update and msf:terrestrial_update, the reads of the two classes this map holds no
 * object of, which `subscribe` runs.
 *
 * Where this differs from the stock database, the model's header says why. In short: a string is stored as it
 * was sent; a change of owner succeeds and queues no event; the per-table logs, which nothing reads, are not
 * kept.
 *
 * No double is computed here: the machine has no floating point. A number is carried as its 64 bits; the host
 * writes its text and reads a number out of text.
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
	CALL_EXIT = 93
};
enum { CLASS_ROOT = 70, CLASS_TERRESTRIAL = 72, CLASS_PHYSICAL = 73 };
enum { FLAG_OPEN = 0x01, FLAG_CLOSE = 0x02, FLAG_PARTIAL = 0x10, FLAG_FULL = 0x20 };
enum { SUBTYPE_ATTACHMENT = 255 };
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

/* The type of a procedure's parameter. A number, a string and null are taken for any of them, as the database
 * takes them: a string for a number is read as a number, a number for an integer is rounded, a half going away
 * from zero, and a number for a text is its text. What does not fit the type makes the request unusable. */
enum { KIND_BIG_INTEGER, KIND_SMALL_INTEGER, KIND_TINY_INTEGER, KIND_DOUBLE, KIND_TEXT };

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

static u64 count_characters(const char* bytes, u64 length) {
	u64 characters = 0;
	for (u64 index = 0; index < length; index++) {
		if (((u8)bytes[index] & 0xC0) != 0x80) {
			characters++;
		}
	}
	return characters;
}

static char number_texts[1024];
static u64 number_texts_used;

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
		if (entry->kind == FIELD_STRING) {
			value->text = entry->text;
			value->text_length = entry->text_length;
		} else {
			if (sizeof(number_texts) - number_texts_used < 40) {
				return 0;
			}
			char* written = number_texts + number_texts_used;
			i64 length = host_call(CALL_FORMAT, (i64)entry->bits, (i64)written, 40, 0, 0);
			if (length < 0 || length > 40) {
				return 0;
			}
			number_texts_used += (u64)length;
			value->text = written;
			value->text_length = (u64)length;
		}
		return count_characters(value->text, value->text_length) <= parameter->limit;
	}
	/* A string for a number is read as the double it writes, by the host. */
	u64 bits = entry->bits;
	if (entry->kind == FIELD_STRING) {
		u8 read[8];
		if (!is_decimal(entry->text, entry->text_length) ||
		    host_call(CALL_NUMBER, (i64)entry->text, (i64)entry->text_length, (i64)read, 0, 0) != 0) {
			return 0;
		}
		bits = read_number(read, 8);
	}
	if (parameter->kind == KIND_DOUBLE) {
		value->bits = bits;
		return 1;
	}
	i64 rounded = 0;
	if (!round_double(bits, &rounded)) {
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

static void write_root(u64 index, const struct root_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_ROOT, index);
	struct text value = make_text(row_bytes, sizeof(row_bytes));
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
	if (length < 0 || length > (i64)sizeof(row_bytes)) {
		return 0;
	}
	struct reader in = { (const u8*)row_bytes, (u64)length, 0, 0 };
	row->parent_class = take_raw(&in, 2);
	row->parent_index = take_raw(&in, 8);
	row->event_count = take_raw(&in, 8);
	row->flags = take_raw(&in, 2);
	row->name_length = take_counted(&in, row->name, sizeof(row->name));
	row->owner = (i64)take_raw(&in, 8);
	if (in.failed) {
		action_failed = 1;
		return 0;
	}
	return 1;
}

static void write_physical(u64 index, const struct physical_row* row) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, CLASS_PHYSICAL, index);
	struct text value = make_text(row_bytes, sizeof(row_bytes));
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
	if (length < 0 || length > (i64)sizeof(row_bytes)) {
		return 0;
	}
	struct reader in = { (const u8*)row_bytes, (u64)length, 0, 0 };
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
	if (in.failed) {
		action_failed = 1;
		return 0;
	}
	return 1;
}

static void clear_object(u64 object_class, u64 index) {
	char key_bytes[96];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	object_key(&key, object_class, index);
	host_call(CALL_CLEAR, (i64)key_bytes, (i64)key.length, 0, 0, 0);
}

static struct root_row counted_root;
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
	return object_class == CLASS_PHYSICAL && read_physical((u64)index, &counted_physical);
}

/* ---- children ---------------------------------------------------------------------------------------- */

enum { MAXIMUM_CHILDREN = 4096 };

static u64 child_indexes[MAXIMUM_CHILDREN];
static char cursor_row[1024];

/* Fills child_indexes with the children of one class, in index order, and returns how many. The key's
 * last element is the child's index in twenty digits, sitting just before the element's closing zero. */
static u64 list_children(u64 parent_class, u64 parent_index, u64 child_class) {
	char begin_bytes[128];
	char end_bytes[128];
	struct text begin = make_text(begin_bytes, sizeof(begin_bytes));
	child_prefix(&begin, parent_class, parent_index, child_class);
	struct text end = make_text(end_bytes, sizeof(end_bytes));
	child_prefix(&end, parent_class, parent_index, child_class);
	put_bytes(&end, "\xff", 1);
	i64 found =
	    host_call(CALL_RANGE, (i64)begin_bytes, (i64)begin.length, (i64)end_bytes, (i64)end.length, MAXIMUM_CHILDREN);
	if (found < 0) {
		action_failed = 1;
		return 0;
	}
	for (i64 index = 0; index < found; index++) {
		i64 length = host_call(CALL_NEXT, (i64)cursor_row, sizeof(cursor_row), 0, 0, 0);
		if (length < 4 || length > (i64)sizeof(cursor_row)) {
			action_failed = 1;
			return 0;
		}
		u64 key_length = read_number((const u8*)cursor_row, 4);
		if (key_length < 21 || key_length + 4 > (u64)length) {
			action_failed = 1;
			return 0;
		}
		const char* digits = cursor_row + 4 + key_length - 21;
		u64 value = 0;
		for (int digit = 0; digit < 20; digit++) {
			value = value * 10 + (u64)(digits[digit] - '0');
		}
		child_indexes[index] = value;
	}
	return (u64)found;
}

static void write_child(int present, u64 parent_class, u64 parent_index, u64 child_class, u64 child_index) {
	char key_bytes[128];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	child_prefix(&key, parent_class, parent_index, child_class);
	put_number_element(&key, child_index, 20);
	host_call(present ? CALL_SET : CALL_CLEAR, (i64)key_bytes, (i64)key.length, (i64)key_bytes, 0, 0);
}

/* The facts the rules read about a physical object, written or cleared with its row in the one transaction. */
static void write_physical_facts(int present, u64 index, const struct physical_row* row) {
	char own_name[32];
	char parent_name[32];
	u64 own_length = object_name(own_name, CLASS_PHYSICAL, index);
	u64 parent_length = object_name(parent_name, row->parent_class, row->parent_index);
	write_number_fact(present, "msf_class", own_name, own_length, CLASS_PHYSICAL);
	write_fact(present, "msf_parent", own_name, own_length, parent_name, parent_length);
	write_number_fact(present, "msf_type", own_name, own_length, row->type);
	write_number_fact(present, "msf_subtype", own_name, own_length, row->subtype);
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

/* Adds an error for each type rule the proposed child would break under this parent. The message is the
 * rule's own: the last column of each answer. No rule speaks of a physical object under a root or under
 * another physical object, so in a map of those two classes this adds nothing. */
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

static u64 listed[MAXIMUM_CHILDREN];

/* A record set of the physical children of an object, each as a child is shown: partial, with its own count
 * of children. */
static void add_physical_children(u64 parent_class, u64 parent_index) {
	u64 count = list_children(parent_class, parent_index, CLASS_PHYSICAL);
	for (u64 child = 0; child < count; child++) {
		listed[child] = child_indexes[child];
	}
	open_record_set();
	for (u64 child = 0; child < count && !action_failed; child++) {
		static struct physical_row row;
		if (!read_physical(listed[child], &row)) {
			action_failed = 1;
			return;
		}
		u64 grandchildren = list_children(CLASS_PHYSICAL, listed[child], CLASS_PHYSICAL);
		add_object_row(physical_text(listed[child], &row, FLAG_PARTIAL, grandchildren));
	}
	close_record_set();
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

static int is_negative(u64 bits) {
	/* Below zero, which minus zero is not. */
	return (bits >> 63) != 0 && (bits << 1) != 0;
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
	if (!type[0].is_null && !type[1].is_null) {
		add_type_violations(parent_class, parent_index, CLASS_PHYSICAL, (u64)type[0].integer, (u64)type[1].integer);
	}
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
	/* This map holds no celestial and no terrestrial object, so both sets are empty. */
	open_record_set();
	close_record_set();
	open_record_set();
	close_record_set();
	add_physical_children(CLASS_ROOT, (u64)index.integer);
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
	u64 count = list_children(CLASS_PHYSICAL, (u64)index.integer, CLASS_PHYSICAL);
	open_record_set();
	add_object_row(physical_text((u64)index.integer, &object, FLAG_FULL, count));
	close_record_set();
	add_physical_children(CLASS_PHYSICAL, (u64)index.integer);
}

/* The read of a class this map holds no object of: the checks, then "does not exist". */
static void absent_update(const char* parameter, const char* noun) {
	const struct parameter index_parameter = { parameter, KIND_BIG_INTEGER, 0 };
	struct value index;
	convert_all(&index_parameter, 1, &index);
	if (request_unusable || reader_refused(index.integer, noun)) {
		return;
	}
	add_error(3, noun, " does not exist");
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

/* set_RMRoot_RMPObject_Open and set_RMPObject_RMPObject_Open: all six validators run and their errors
 * accumulate; then the parent's count advances, the row is made, and one open event names the new child. */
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

static u64 doomed[MAXIMUM_CHILDREN];

/* Deletes a physical object and every physical object under it. An object is deleted as it is reached, so one
 * that is its own ancestor, which a move can make, is reached once. */
static void delete_subtree(u64 index) {
	u64 waiting = 0;
	doomed[waiting++] = index;
	while (waiting > 0 && !action_failed) {
		u64 next = doomed[--waiting];
		static struct physical_row row;
		if (!read_physical(next, &row)) {
			continue;
		}
		u64 count = list_children(CLASS_PHYSICAL, next, CLASS_PHYSICAL);
		if (count > MAXIMUM_CHILDREN - waiting) {
			action_failed = 1;
			return;
		}
		for (u64 child = 0; child < count; child++) {
			doomed[waiting++] = child_indexes[child];
		}
		write_physical_facts(0, next, &row);
		write_child(0, row.parent_class, row.parent_index, CLASS_PHYSICAL, next);
		clear_object(CLASS_PHYSICAL, next);
	}
}

/* set_RMRoot_RMPObject_Close and set_RMPObject_RMPObject_Close. Nothing checks that the closed object is a
 * child of the object the action names, and the stock behaviour is kept: any physical object closes, with
 * everything under it, and the one event is on the object named. */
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
	if (values[2].integer == 0 && list_children(CLASS_PHYSICAL, (u64)closed, CLASS_PHYSICAL) != 0) {
		add_error(6, "twRMPObjectIx_Close", " is not empty");
		return;
	}
	u64 event_count = 0;
	if (action_failed || !object_exists(CLASS_PHYSICAL, closed) || !advance(parent_class, parent_index, &event_count)) {
		add_error(-1, "Failed to delete RMPObject", "");
		return;
	}
	delete_subtree((u64)closed);
	put_close_event(parent_class, parent_index, (u64)closed, event_count);
}

/* set_RMPObject_Parent: a close on the old parent, the move, an open on the new parent, in that order.
 * Nothing checks for a cycle, and the stock behaviour is kept: an object may be moved under itself or under
 * its own descendant. The object's own count, transform and descendants are untouched. */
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
	} else if (new_class == CLASS_ROOT || new_class == CLASS_PHYSICAL) {
		if (!has_index || !object_exists((u64)new_class, new_index)) {
			refusal = "twObjectIx is invalid";
		}
	} else if (new_class == CLASS_TERRESTRIAL) {
		refusal = "twObjectIx is invalid";
	} else {
		refusal = "wClass is invalid";
	}
	if (refusal != 0) {
		add_error(99, refusal, "");
		return;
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
	} else if (same_text(request_action, request_action_length, "msf:celestial_update")) {
		absent_update("twRMCObjectIx", "CObject");
	} else if (same_text(request_action, request_action_length, "msf:terrestrial_update")) {
		absent_update("twRMTObjectIx", "TObject");
	} else if (same_text(request_action, request_action_length, "msf:seed")) {
		seed();
	} else {
		/* What the stock service answers an event it has no handler for. */
		bare_answer = "{\"nResult\":-1}";
	}
	finish(&out);
	/* The second argument tells the host whether what was written may be kept: only a clean success. */
	int keep = bare_answer == 0 && !request_unusable && !action_failed && !body.overflowed && error_count == 0;
	host_call(CALL_EXIT, (i64)out.length, keep, 0, 0, 0);
	for (;;) {
	}
}
