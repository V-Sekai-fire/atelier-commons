/*
 * map_guest.c
 *
 * This source file is part of the FoundationDB open source project
 *
 * Copyright 2013-2026 Apple Inc. and the FoundationDB project authors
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
 * run once per action by map_host.h. Each action below follows the procedure it names in
 * MetaversalCorp/MSF_Map_Db at 2bbea1a0 (MySQL/Procedures, Apache-2.0): the same checks in the same order
 * with the same messages, the same object text, the same events.
 *
 * What the map allows is not decided here. Who may write, and which types may sit under which, are asked
 * of the rules (map_rules.h) through the query call. A query that comes back incomplete fails the action:
 * no answer from a search that was cut short is not a "no".
 *
 * Actions so far: RMRoot:update, RMRoot:rmpobject_open, RMPObject:update, RMPObject:name, and msf:seed,
 * which writes the root the stock install script creates and is not reachable from a socket.
 *
 * Known differences from the stock service, all in how a request is read before any procedure runs:
 *   - a parameter that must be a number is refused when given as a string, and the reverse, where MySQL
 *     would convert; a number with a fraction is refused for an integer parameter;
 *   - a string is stored as it was sent and escaped when written into object text, by the rules of
 *     JavaScript's JSON.stringify. Upstream doubles apostrophes and backslashes before storing and writes the
 *     stored text out unescaped;
 *   - the per-table logs (RM*ObjectLog), which nothing reads, are not kept;
 *   - a resource name of the form "~x:digits" is stored and returned as given, not rewritten to an
 *     address on somebody else's network.
 *
 * No double is computed here: the machine has no floating point. A number is carried as its 64 bits, and
 * its stock text comes from the host's format call.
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
	CALL_EXIT = 93
};
enum { CLASS_ROOT = 70, CLASS_PHYSICAL = 73 };
enum { FLAG_OPEN = 0x01, FLAG_PARTIAL = 0x10, FLAG_FULL = 0x20 };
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

/* ---- the request ----------------------------------------------------------------------------------- */

struct field {
	const char* name;
	u64 name_length;
	u8 kind;
	u64 bits;
	u8 is_integer;
	i64 integer;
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
			if (length - offset < 17) {
				return 0;
			}
			entry->bits = read_number(bytes + offset, 8);
			entry->is_integer = bytes[offset + 8];
			entry->integer = (i64)read_number(bytes + offset + 9, 8);
			offset += 17;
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

/* A bound parameter. `given` is 0 when the request cannot be made into a call at all. */
struct integer_parameter {
	int given;
	int is_null;
	i64 value;
};

struct double_parameter {
	int given;
	int is_null;
	u64 bits;
};

struct string_parameter {
	int given;
	int is_null;
	char bytes[512];
	u64 length;
};

static int request_unusable;

static struct integer_parameter integer_of(const char* name) {
	struct integer_parameter parameter = { 0, 0, 0 };
	const struct field* entry = find_field(name);
	if (entry == 0 || entry->kind == FIELD_STRING || (entry->kind == FIELD_NUMBER && !entry->is_integer)) {
		request_unusable = 1;
		return parameter;
	}
	parameter.given = 1;
	parameter.is_null = entry->kind == FIELD_NULL;
	parameter.value = entry->integer;
	return parameter;
}

static struct double_parameter double_of(const char* name) {
	struct double_parameter parameter = { 0, 0, 0 };
	const struct field* entry = find_field(name);
	if (entry == 0 || entry->kind == FIELD_STRING) {
		request_unusable = 1;
		return parameter;
	}
	parameter.given = 1;
	parameter.is_null = entry->kind == FIELD_NULL;
	parameter.bits = entry->bits;
	return parameter;
}

/* A string, kept as it was sent. `maximum_characters` is the column's width; a longer string is an error from
 * the database upstream, and unusable here. */
static void string_of(const char* name, u64 maximum_characters, struct string_parameter* parameter) {
	const struct field* entry = find_field(name);
	parameter->given = 0;
	parameter->is_null = 0;
	parameter->length = 0;
	if (entry == 0 || entry->kind == FIELD_NUMBER) {
		request_unusable = 1;
		return;
	}
	parameter->given = 1;
	parameter->is_null = entry->kind == FIELD_NULL;
	if (parameter->is_null) {
		return;
	}
	u64 characters = 0;
	for (u64 index = 0; index < entry->text_length; index++) {
		u8 byte = (u8)entry->text[index];
		if ((byte & 0xC0) != 0x80) {
			characters++;
		}
		if (characters > maximum_characters || parameter->length >= sizeof(parameter->bytes)) {
			request_unusable = 1;
			return;
		}
		parameter->bytes[parameter->length++] = (char)byte;
	}
}

/* ---- errors ---------------------------------------------------------------------------------------- */

enum { MAXIMUM_ERRORS = 64 };

static i64 error_codes[MAXIMUM_ERRORS];
static const char* error_messages[MAXIMUM_ERRORS];
static u64 error_message_lengths[MAXIMUM_ERRORS];
static u64 error_count;
static int action_failed; /* something no error row describes: the answer is the bare failure */

static void add_error_bytes(i64 code, const char* message, u64 length) {
	if (error_count >= MAXIMUM_ERRORS) {
		action_failed = 1;
		return;
	}
	error_codes[error_count] = code;
	error_messages[error_count] = message;
	error_message_lengths[error_count] = length;
	error_count++;
}

static void add_error(i64 code, const char* message) {
	add_error_bytes(code, message, length_of(message));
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

static void set_fact(const char* relation, const char* first, u64 first_length, const char* second, u64 second_length) {
	char bytes[256];
	struct text forward = make_text(bytes, sizeof(bytes));
	put_word(&forward, "edb");
	put_word(&forward, relation);
	put_element(&forward, first, first_length);
	put_element(&forward, second, second_length);
	host_call(CALL_SET, (i64)bytes, (i64)forward.length, (i64)bytes, 0, 0);
	struct text reverse = make_text(bytes, sizeof(bytes));
	put_word(&reverse, "edbr");
	put_word(&reverse, relation);
	put_element(&reverse, second, second_length);
	put_element(&reverse, first, first_length);
	host_call(CALL_SET, (i64)bytes, (i64)reverse.length, (i64)bytes, 0, 0);
}

static void set_number_fact(const char* relation, const char* name, u64 name_length, u64 value) {
	char digits[8];
	struct text number = make_text(digits, sizeof(digits));
	put_padded(&number, value, 3);
	set_fact(relation, name, name_length, digits, number.length);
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

/* ---- rows -------------------------------------------------------------------------------------------- */

struct root_row {
	u64 parent_class;
	u64 parent_index;
	u64 event_count;
	u64 owner;
	char name[200];
	u64 name_length;
};

struct physical_row {
	u64 parent_class;
	u64 parent_index;
	u64 event_count;
	u64 type;
	u64 subtype;
	u64 fiction;
	u64 movable;
	u64 owner;
	u64 resource;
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
	put_raw(&value, row->owner, 8);
	put_counted(&value, row->name, row->name_length);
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
	row->owner = take_raw(&in, 8);
	row->name_length = take_counted(&in, row->name, sizeof(row->name));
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
	put_raw(&value, row->type, 1);
	put_raw(&value, row->subtype, 1);
	put_raw(&value, row->fiction, 1);
	put_raw(&value, row->movable, 1);
	put_raw(&value, row->owner, 8);
	put_raw(&value, row->resource, 8);
	for (int index_of = 0; index_of < 10; index_of++) {
		put_raw(&value, row->transform[index_of], 8);
	}
	for (int index_of = 0; index_of < 3; index_of++) {
		put_raw(&value, row->bound[index_of], 8);
	}
	put_counted(&value, row->name, row->name_length);
	put_counted(&value, row->resource_name, row->resource_name_length);
	put_counted(&value, row->reference, row->reference_length);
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
	row->type = take_raw(&in, 1);
	row->subtype = take_raw(&in, 1);
	row->fiction = take_raw(&in, 1);
	row->movable = take_raw(&in, 1);
	row->owner = take_raw(&in, 8);
	row->resource = take_raw(&in, 8);
	for (int index_of = 0; index_of < 10; index_of++) {
		row->transform[index_of] = take_raw(&in, 8);
	}
	for (int index_of = 0; index_of < 3; index_of++) {
		row->bound[index_of] = take_raw(&in, 8);
	}
	row->name_length = take_counted(&in, row->name, sizeof(row->name));
	row->resource_name_length = take_counted(&in, row->resource_name, sizeof(row->resource_name));
	row->reference_length = take_counted(&in, row->reference, sizeof(row->reference));
	if (in.failed) {
		action_failed = 1;
		return 0;
	}
	return 1;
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

static void set_child(u64 parent_class, u64 parent_index, u64 child_class, u64 child_index) {
	char key_bytes[128];
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	child_prefix(&key, parent_class, parent_index, child_class);
	put_number_element(&key, child_index, 20);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)key_bytes, 0, 0);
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
	/* The planted build: the rules are not asked. The gate requires map_guest_test to fail on it. */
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
 * rule's own: the last column of each answer. */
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
		add_error_bytes(21, violation_messages[index], column_length);
	}
}

/* ---- object text, as the stock Format_ functions and call_RM*_Select write it ------------------------ */

static void put_head(struct text* out,
                     u64 parent_class,
                     u64 parent_index,
                     u64 object_class,
                     u64 index,
                     u64 flags,
                     u64 event_count) {
	put(out, "{ \"wClass_Parent\": ");
	put_unsigned(out, parent_class);
	put(out, ", \"twParentIx\": ");
	put_unsigned(out, parent_index);
	put(out, ", \"wClass_Object\": ");
	put_unsigned(out, object_class);
	put(out, ", \"twObjectIx\": ");
	put_unsigned(out, index);
	put(out, ", \"wFlags\": ");
	put_unsigned(out, flags);
	put(out, ", \"twEventIz\": ");
	put_unsigned(out, event_count);
	put(out, " }");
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

static void put_physical_name(struct text* out, const char* name, u64 length) {
	put(out, "{ \"wsRMPObjectId\": \"");
	put_inside_string(out, name, length);
	put(out, "\" }");
}

/* The members a physical object's text and its open event share, from pName to pBound. */
static void put_physical_members(struct text* out, const struct physical_row* row) {
	put(out, "\"pName\": ");
	put_physical_name(out, row->name, row->name_length);
	put(out, ", \"pType\": { \"bType\": ");
	put_unsigned(out, row->type);
	put(out, ", \"bSubtype\": ");
	put_unsigned(out, row->subtype);
	put(out, ", \"bFiction\": ");
	put_unsigned(out, row->fiction);
	put(out, ", \"bMovable\": ");
	put_unsigned(out, row->movable);
	put(out, " }, \"pOwner\": { \"twRPersonaIx\": ");
	put_unsigned(out, row->owner);
	put(out, " }, \"pResource\": { \"qwResource\": ");
	put_signed(out, (i64)row->resource);
	put(out, ", \"sName\": \"");
	put_inside_string(out, row->resource_name, row->resource_name_length);
	put(out, "\", \"sReference\": \"");
	put_inside_string(out, row->reference, row->reference_length);
	put(out, "\" }, \"pTransform\": { \"Position\": ");
	put_list(out, &row->transform[0], 3);
	put(out, ", \"Rotation\": ");
	put_list(out, &row->transform[3], 4);
	put(out, ", \"Scale\": ");
	put_list(out, &row->transform[7], 3);
	put(out, " }, \"pBound\": { \"Max\": ");
	put_list(out, row->bound, 3);
	put(out, " }");
}

static char object_text[8192];

static u64 physical_text(u64 index, const struct physical_row* row, u64 flags, u64 children) {
	struct text out = make_text(object_text, sizeof(object_text));
	put(&out, "{ \"pObjectHead\": ");
	put_head(&out, row->parent_class, row->parent_index, CLASS_PHYSICAL, index, flags, row->event_count);
	put(&out, ", \"twRMPObjectIx\": ");
	put_unsigned(&out, index);
	put(&out, ", ");
	put_physical_members(&out, row);
	put(&out, ", \"nChildren\": ");
	put_unsigned(&out, children);
	put(&out, " }");
	if (out.overflowed) {
		action_failed = 1;
	}
	return out.length;
}

static u64 root_text(u64 index, const struct root_row* row, u64 flags) {
	struct text out = make_text(object_text, sizeof(object_text));
	put(&out, "{ \"pObjectHead\": ");
	put_head(&out, row->parent_class, row->parent_index, CLASS_ROOT, index, flags, row->event_count);
	put(&out, ", \"twRMRootIx\": ");
	put_unsigned(&out, index);
	put(&out, ", \"pName\": { \"wsRMRootId\": \"");
	put_inside_string(&out, row->name, row->name_length);
	put(&out, "\" }, \"pOwner\": { \"twRPersonaIx\": ");
	put_unsigned(&out, row->owner);
	put(&out, " }");
	put(&out, " }");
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
	put(&body, rows_in_set++ == 0 ? "{\"Object\":\"" : ",{\"Object\":\"");
	put_inside_string(&body, object_text, length);
	put(&body, "\"}");
}

/* ---- events -------------------------------------------------------------------------------------------- */

static char event_bytes[8192];

static struct text begin_event(const char* type,
                               u64 object_class,
                               u64 index,
                               u64 child_class,
                               u64 child_index,
                               u64 flags,
                               u64 event_count) {
	struct text event = make_text(event_bytes, sizeof(event_bytes));
	put(&event, "{ \"sType\": \"");
	put(&event, type);
	put(&event, "\", \"pControl\": { \"wClass_Object\": ");
	put_unsigned(&event, object_class);
	put(&event, ", \"twObjectIx\": ");
	put_unsigned(&event, index);
	put(&event, ", \"wClass_Child\": ");
	put_unsigned(&event, child_class);
	put(&event, ", \"twChildIx\": ");
	put_unsigned(&event, child_index);
	put(&event, ", \"wFlags\": ");
	put_unsigned(&event, flags);
	put(&event, ", \"twEventIz\": ");
	put_unsigned(&event, event_count);
	put(&event, " }");
	return event;
}

/* Appends the event to the log, in the order events are made, and moves the head the roles watch. */
static void push_event(struct text* event) {
	char key_bytes[96];
	char digits[24];
	if (event->overflowed) {
		action_failed = 1;
		return;
	}
	u64 sequence = take_counter("event_next", 0, 0, 1);
	struct text key = make_text(key_bytes, sizeof(key_bytes));
	put_word(&key, "msf");
	put_word(&key, "event");
	put_number_element(&key, sequence, 20);
	host_call(CALL_SET, (i64)key_bytes, (i64)key.length, (i64)event->bytes, (i64)event->length, 0);
	struct text head = make_text(key_bytes, sizeof(key_bytes));
	put_word(&head, "msf");
	put_word(&head, "event_head");
	struct text number = make_text(digits, sizeof(digits));
	put_padded(&number, sequence, 20);
	host_call(CALL_SET, (i64)key_bytes, (i64)head.length, (i64)digits, (i64)number.length, 0);
}

/* ---- actions --------------------------------------------------------------------------------------------- */

/* get_RMRoot_Update.sql */
static void root_update(void) {
	struct integer_parameter index = integer_of("twRMRootIx");
	if (request_unusable) {
		return;
	}
	i64 root_index = index.is_null ? 0 : index.value;
	if (request_persona < 0) {
		add_error(1, "Session is invalid");
	}
	if (root_index <= 0) {
		add_error(2, "Root is invalid");
	}
	if (error_count != 0) {
		return;
	}
	struct root_row root;
	if (!read_root((u64)root_index, &root)) {
		add_error(3, "Root does not exist");
		return;
	}
	open_record_set();
	add_object_row(root_text((u64)root_index, &root, FLAG_FULL));
	close_record_set();
	/* The celestial and terrestrial children: none can be made yet, so both sets are empty. */
	open_record_set();
	close_record_set();
	open_record_set();
	close_record_set();
	open_record_set();
	u64 count = list_children(CLASS_ROOT, (u64)root_index, CLASS_PHYSICAL);
	static u64 listed[MAXIMUM_CHILDREN];
	for (u64 child = 0; child < count; child++) {
		listed[child] = child_indexes[child];
	}
	for (u64 child = 0; child < count && !action_failed; child++) {
		struct physical_row row;
		if (!read_physical(listed[child], &row)) {
			action_failed = 1;
			return;
		}
		u64 grandchildren = list_children(CLASS_PHYSICAL, listed[child], CLASS_PHYSICAL);
		add_object_row(physical_text(listed[child], &row, FLAG_PARTIAL, grandchildren));
	}
	close_record_set();
}

/* get_RMPObject_Update.sql */
static void physical_update(void) {
	struct integer_parameter index = integer_of("twRMPObjectIx");
	if (request_unusable) {
		return;
	}
	i64 object_index = index.is_null ? 0 : index.value;
	if (request_persona < 0) {
		add_error(1, "Session is invalid");
	}
	if (object_index <= 0) {
		add_error(2, "PObject is invalid");
	}
	if (error_count != 0) {
		return;
	}
	struct physical_row object;
	if (!read_physical((u64)object_index, &object)) {
		add_error(3, "PObject does not exist");
		return;
	}
	u64 count = list_children(CLASS_PHYSICAL, (u64)object_index, CLASS_PHYSICAL);
	static u64 listed[MAXIMUM_CHILDREN];
	for (u64 child = 0; child < count; child++) {
		listed[child] = child_indexes[child];
	}
	open_record_set();
	add_object_row(physical_text((u64)object_index, &object, FLAG_FULL, count));
	close_record_set();
	open_record_set();
	for (u64 child = 0; child < count && !action_failed; child++) {
		struct physical_row row;
		if (!read_physical(listed[child], &row)) {
			action_failed = 1;
			return;
		}
		u64 grandchildren = list_children(CLASS_PHYSICAL, listed[child], CLASS_PHYSICAL);
		add_object_row(physical_text(listed[child], &row, FLAG_PARTIAL, grandchildren));
	}
	close_record_set();
}

static int is_negative(u64 bits) {
	/* Below zero, which minus zero is not. */
	return (bits >> 63) != 0 && (bits << 1) != 0;
}

static void check_flag(const struct integer_parameter* parameter,
                       const char* null_message,
                       const char* invalid_message) {
	if (parameter->is_null) {
		add_error(21, null_message);
	} else if (parameter->value < 0 || parameter->value > 1) {
		add_error(21, invalid_message);
	}
}

/* set_RMRoot_RMPObject_Open.sql, with call_RMRoot_Validate and the call_RMPObject_Validate_ procedures. */
static void root_open_physical(void) {
	static struct string_parameter name;
	static struct string_parameter resource_name;
	static struct string_parameter reference;
	static const char* transform_names[10] = { "Transform_Position_dX", "Transform_Position_dY",
		                                       "Transform_Position_dZ", "Transform_Rotation_dX",
		                                       "Transform_Rotation_dY", "Transform_Rotation_dZ",
		                                       "Transform_Rotation_dW", "Transform_Scale_dX",
		                                       "Transform_Scale_dY",    "Transform_Scale_dZ" };
	static const char* transform_messages[10] = {
		"Transform_Position_dX is NULL or NaN", "Transform_Position_dY is NULL or NaN",
		"Transform_Position_dZ is NULL or NaN", "Transform_Rotation_dX is NULL or NaN",
		"Transform_Rotation_dY is NULL or NaN", "Transform_Rotation_dZ is NULL or NaN",
		"Transform_Rotation_dW is NULL or NaN", "Transform_Scale_dX is NULL or NaN",
		"Transform_Scale_dY is NULL or NaN",    "Transform_Scale_dZ is NULL or NaN"
	};
	static const char* bound_names[3] = { "Bound_dX", "Bound_dY", "Bound_dZ" };
	static const char* bound_null_messages[3] = { "Bound_dX is NULL or NaN",
		                                          "Bound_dY is NULL or NaN",
		                                          "Bound_dZ is NULL or NaN" };
	static const char* bound_invalid_messages[3] = { "Bound_dX is invalid",
		                                             "Bound_dY is invalid",
		                                             "Bound_dZ is invalid" };

	struct integer_parameter index = integer_of("twRMRootIx");
	string_of("Name_wsRMPObjectId", 48, &name);
	struct integer_parameter type = integer_of("Type_bType");
	struct integer_parameter subtype = integer_of("Type_bSubtype");
	struct integer_parameter fiction = integer_of("Type_bFiction");
	struct integer_parameter movable = integer_of("Type_bMovable");
	struct integer_parameter owner = integer_of("Owner_twRPersonaIx");
	struct integer_parameter resource = integer_of("Resource_qwResource");
	string_of("Resource_sName", 48, &resource_name);
	string_of("Resource_sReference", 128, &reference);
	struct double_parameter transform[10];
	struct double_parameter bound[3];
	for (int part = 0; part < 10; part++) {
		transform[part] = double_of(transform_names[part]);
	}
	for (int part = 0; part < 3; part++) {
		bound[part] = double_of(bound_names[part]);
	}
	/* The four type columns are one unsigned byte each upstream; a value outside it is the database's error. */
	if ((!type.is_null && (type.value < 0 || type.value > 255)) ||
	    (!subtype.is_null && (subtype.value < 0 || subtype.value > 255)) ||
	    (!fiction.is_null && (fiction.value < 0 || fiction.value > 255)) ||
	    (!movable.is_null && (movable.value < 0 || movable.value > 255))) {
		request_unusable = 1;
	}
	if (request_unusable) {
		return;
	}
	i64 root_index = index.is_null ? 0 : index.value;

	/* call_RMRoot_Validate: one error at most, in this order. */
	struct root_row root;
	int known = root_index > 0 && read_root((u64)root_index, &root);
	if (request_persona <= 0) {
		add_error(1, "twRPersonaIx is invalid");
	} else if (root_index <= 0) {
		add_error(2, "twRMRootIx is invalid");
	} else if (!known) {
		add_error(3, "twRMRootIx is unknown");
	} else if (!may_write(request_persona)) {
		add_error(4, "Invalid rights");
	}
	if (error_count != 0 || action_failed) {
		return;
	}

	/* The field checks all run, and every failure is reported. */
	if (name.is_null) {
		add_error(21, "Name_wsRMPObjectId is NULL");
	}
	if (type.is_null) {
		add_error(21, "Type_bType is NULL");
	}
	if (subtype.is_null) {
		add_error(21, "Type_bSubtype is NULL");
	}
	check_flag(&fiction, "Type_bFiction is NULL", "Type_bFiction is invalid");
	check_flag(&movable, "Type_bMovable is NULL", "Type_bMovable is invalid");
	if (!type.is_null && !subtype.is_null) {
		add_type_violations(CLASS_ROOT, (u64)root_index, CLASS_PHYSICAL, (u64)type.value, (u64)subtype.value);
	}
	if (owner.is_null) {
		add_error(21, "Owner_twRPersonaIx is NULL");
	} else if (owner.value < 1 || owner.value > 0x0000FFFFFFFFFFFC) {
		add_error(21, "Owner_twRPersonaIx is invalid");
	}
	if (resource.is_null) {
		add_error(21, "Resource_qwResource is NULL");
	}
	if (resource_name.is_null) {
		add_error(21, "Resource_sName is NULL");
	}
	if (reference.is_null) {
		add_error(21, "Resource_sReference is NULL");
	}
	for (int part = 0; part < 10; part++) {
		if (transform[part].is_null) {
			add_error(21, transform_messages[part]);
		}
	}
	for (int part = 0; part < 3; part++) {
		if (bound[part].is_null) {
			add_error(21, bound_null_messages[part]);
		} else if (is_negative(bound[part].bits)) {
			add_error(21, bound_invalid_messages[part]);
		}
	}
	if (error_count != 0 || action_failed) {
		return;
	}

	/* call_RMRoot_Event_RMPObject_Open: the root's event count is read, then raised; the object is made. */
	u64 event_count = root.event_count;
	root.event_count++;
	write_root((u64)root_index, &root);
	u64 opened = take_counter("next", CLASS_PHYSICAL, 2, index_base());
	static struct physical_row row;
	row.parent_class = CLASS_ROOT;
	row.parent_index = (u64)root_index;
	row.event_count = 0;
	row.type = (u64)type.value;
	row.subtype = (u64)subtype.value;
	row.fiction = (u64)fiction.value;
	row.movable = (u64)movable.value;
	row.owner = (u64)owner.value;
	row.resource = (u64)resource.value;
	for (int part = 0; part < 10; part++) {
		row.transform[part] = transform[part].bits;
	}
	for (int part = 0; part < 3; part++) {
		row.bound[part] = bound[part].bits;
	}
	row.name_length = name.length;
	memcpy(row.name, name.bytes, name.length);
	row.resource_name_length = resource_name.length;
	memcpy(row.resource_name, resource_name.bytes, resource_name.length);
	row.reference_length = reference.length;
	memcpy(row.reference, reference.bytes, reference.length);
	write_physical(opened, &row);
	set_child(CLASS_ROOT, (u64)root_index, CLASS_PHYSICAL, opened);

	/* The facts the rules read, written with the row in this one transaction. */
	char own_name[32];
	char parent_name[32];
	u64 own_length = object_name(own_name, CLASS_PHYSICAL, opened);
	u64 parent_length = object_name(parent_name, CLASS_ROOT, (u64)root_index);
	set_number_fact("msf_class", own_name, own_length, CLASS_PHYSICAL);
	set_fact("msf_parent", own_name, own_length, parent_name, parent_length);
	set_number_fact("msf_type", own_name, own_length, row.type);
	set_number_fact("msf_subtype", own_name, own_length, row.subtype);

	struct text event =
	    begin_event("RMPOBJECT_OPEN", CLASS_ROOT, (u64)root_index, CLASS_PHYSICAL, opened, FLAG_OPEN, event_count);
	put(&event, ", \"pObject\": { }, \"pChild\": { ");
	put_physical_members(&event, &row);
	put(&event, " }, \"pChange\": { } }");
	push_event(&event);

	open_record_set();
	put(&body, "{\"twRMPObjectIx\":");
	put_unsigned(&body, opened);
	put(&body, "}");
	close_record_set();
}

/* set_RMPObject_Name.sql, with call_RMPObject_Validate and call_RMPObject_Event_Name. */
static void physical_name(void) {
	static struct string_parameter name;
	struct integer_parameter index = integer_of("twRMPObjectIx");
	string_of("Name_wsRMPObjectId", 48, &name);
	if (request_unusable) {
		return;
	}
	i64 object_index = index.is_null ? 0 : index.value;
	static struct physical_row row;
	int known = object_index > 0 && read_physical((u64)object_index, &row);
	if (request_persona <= 0) {
		add_error(1, "twRPersonaIx is invalid");
	} else if (object_index <= 0) {
		add_error(2, "twRMPObjectIx is invalid");
	} else if (!known) {
		add_error(3, "twRMPObjectIx is unknown");
	} else if (!may_write(request_persona)) {
		add_error(4, "Invalid rights");
	}
	if (error_count != 0 || action_failed) {
		return;
	}
	if (name.is_null) {
		add_error(21, "Name_wsRMPObjectId is NULL");
		return;
	}
	u64 event_count = row.event_count;
	row.event_count++;
	row.name_length = name.length;
	memcpy(row.name, name.bytes, name.length);
	write_physical((u64)object_index, &row);

	struct text event = begin_event("NAME", CLASS_PHYSICAL, (u64)object_index, 0, 0, FLAG_PARTIAL, event_count);
	put(&event, ", \"pObject\": { \"pName\": ");
	put_physical_name(&event, row.name, row.name_length);
	put(&event, " }, \"pChild\": { }, \"pChange\": { } }");
	push_event(&event);
}

/* The root the stock install creates: root 1 under 52/1, named Root, owned by persona 1. Writes nothing
 * when it is already there. */
static void seed(void) {
	struct root_row root;
	/* The root's index is 1 unless the request names another, as a map over an upstream origin does. */
	u64 seeded = 1;
	const struct field* named = find_field("twRMRootIx");
	if (named != 0 && named->kind == FIELD_NUMBER && named->is_integer && named->integer > 0) {
		seeded = (u64)named->integer;
	}
	if (read_root(seeded, &root)) {
		return;
	}
	if (action_failed) {
		return;
	}
	root.parent_class = 52;
	root.parent_index = 1;
	root.event_count = 0;
	root.owner = 1;
	root.name_length = 4;
	memcpy(root.name, "Root", 4);
	write_root(seeded, &root);
	char name[32];
	u64 name_length = object_name(name, CLASS_ROOT, seeded);
	set_number_fact("msf_class", name, name_length, CLASS_ROOT);
	set_fact("msf_admin", "00000000000000000001", 20, "yes", 3);
}

/* ---- the entry ---------------------------------------------------------------------------------------------- */

static void finish(struct text* out) {
	if (request_unusable || action_failed || body.overflowed) {
		out->length = 0;
		out->overflowed = 0;
		put(out, "{\"nResult\":-1,\"aResultSet\":[]}");
	} else if (error_count != 0) {
		put(out, "{\"nResult\":");
		put_signed(out, -1 - (i64)error_count);
		put(out, ",\"aResultSet\":[[");
		for (u64 index = 0; index < error_count; index++) {
			put(out, index == 0 ? "{\"dwError\":" : ",{\"dwError\":");
			put_signed(out, error_codes[index]);
			put(out, ",\"sError\":\"");
			put_inside_string(out, error_messages[index], error_message_lengths[index]);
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
	} else if (same_text(request_action, request_action_length, "RMRoot:rmpobject_open")) {
		root_open_physical();
	} else if (same_text(request_action, request_action_length, "RMPObject:update")) {
		physical_update();
	} else if (same_text(request_action, request_action_length, "RMPObject:name")) {
		physical_name();
	} else if (same_text(request_action, request_action_length, "msf:seed")) {
		seed();
	} else {
		request_unusable = 1;
	}
	finish(&out);
	/* The second argument tells the host whether what was written may be kept: only a clean success. */
	int keep = !request_unusable && !action_failed && !body.overflowed && error_count == 0;
	host_call(CALL_EXIT, (i64)out.length, keep, 0, 0, 0);
	for (;;) {
	}
}
