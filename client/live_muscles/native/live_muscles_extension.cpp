/*
 * live_muscles_extension.cpp
 * SPDX-License-Identifier: MIT
 * Copyright (c) 2026 K. S. Ernest (iFire) Lee
 */
// The class LiveMuscles, on the engine's C interface alone (gdextension_interface.h):
//   open(model, motions, clips)  the bytes of body.mjb, muscle_motions.bin and walk.clips; what is wrong, or nothing
//   setting(name, value)           a setting, as listed below; what is wrong, or nothing
//   follow(played)               clip, seconds, switched, the turn of its space by rows, its size, its origin, a clock:
//                                17 numbers. The person's parts as BodyPose.numbers() has them, or none
//   points()                     x y z and activation, eight a muscle, when there are new ones
//   share(clock)                 how far what is drawn now is from the tick before to the last one
//   status()                     see the end of this file's `status`
//   stopped(), muscles()        text
//   neck_height()                of the skeleton, standing
#include "gdextension_interface.h"
#include "live_body.h"

#include <cstring>
#include <memory>

namespace {

using live_muscles::LiveBody;

enum class Kind { Text, Bytes, Real, Reals, Wides };

struct Method {
	const char* name;
	std::vector<Kind> takes;
	Kind gives;
};

enum Which { OPEN, SET, FOLLOW, POINTS, SHARE, STATUS, STOPPED, MUSCLES, NECK_HEIGHT };

const Method METHODS[] = {
	{ "open", { Kind::Bytes, Kind::Bytes, Kind::Bytes }, Kind::Text },
	{ "setting", { Kind::Text, Kind::Real }, Kind::Text },
	{ "follow", { Kind::Wides }, Kind::Wides },
	{ "points", {}, Kind::Reals },
	{ "share", { Kind::Real }, Kind::Real },
	{ "status", {}, Kind::Wides },
	{ "stopped", {}, Kind::Text },
	{ "muscles", {}, Kind::Text },
	{ "neck_height", {}, Kind::Real },
};

struct Engine {
	GDExtensionClassLibraryPtr library;
	GDExtensionInterfaceStringNameNewWithLatin1Chars name_new;
	GDExtensionInterfaceStringNewWithLatin1Chars string_new;
	GDExtensionInterfaceStringToUtf8Chars string_read;
	GDExtensionInterfaceClassdbRegisterExtensionClass4 register_class;
	GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
	GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
	GDExtensionInterfaceClassdbConstructObject2 construct;
	GDExtensionInterfaceObjectSetInstance set_instance;
	GDExtensionInterfacePackedByteArrayOperatorIndexConst byte_of;
	GDExtensionInterfacePackedFloat32ArrayOperatorIndex real_at;
	GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst wide_of;
	GDExtensionInterfacePackedFloat64ArrayOperatorIndex wide_at;
	GDExtensionPtrBuiltInMethod bytes_size, reals_resize, wides_size, wides_resize;
	GDExtensionPtrConstructor reals_new, wides_new;
	GDExtensionPtrDestructor text_free, bytes_free, reals_free, wides_free;
	GDExtensionVariantFromTypeConstructorFunc from_text, from_real, from_reals, from_wides;
	GDExtensionTypeFromVariantConstructorFunc to_text, to_bytes, to_real, to_wides;
} engine;

// Names and texts live as long as the program: the engine keeps none of ours.
struct Name {
	void* data = nullptr;
	explicit Name(const char* text) { engine.name_new(&data, text, true); }
};
struct Text {
	void* data = nullptr;
	explicit Text(const char* text) { engine.string_new(&data, text); }
};

struct Slot { // an engine value of any of the kinds
	alignas(8) unsigned char data[16] = {};
};

GDExtensionVariantType engine_type(Kind kind) {
	switch (kind) {
	case Kind::Text:
		return GDEXTENSION_VARIANT_TYPE_STRING;
	case Kind::Bytes:
		return GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
	case Kind::Real:
		return GDEXTENSION_VARIANT_TYPE_FLOAT;
	case Kind::Reals:
		return GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY;
	case Kind::Wides:
		break;
	}
	return GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
}

std::vector<unsigned char> bytes_of(GDExtensionConstTypePtr from) {
	int64_t size = 0;
	engine.bytes_size(const_cast<GDExtensionTypePtr>(from), nullptr, &size, 0);
	if (size <= 0) {
		return {};
	}
	const unsigned char* first = engine.byte_of(from, 0);
	return { first, first + size };
}

std::vector<double> wides_of(GDExtensionConstTypePtr from) {
	int64_t size = 0;
	engine.wides_size(const_cast<GDExtensionTypePtr>(from), nullptr, &size, 0);
	if (size <= 0) {
		return {};
	}
	const double* first = engine.wide_of(from, 0);
	return { first, first + size };
}

std::string text_of(GDExtensionConstTypePtr from) {
	std::string text(static_cast<size_t>(engine.string_read(from, nullptr, 0)), '\0');
	engine.string_read(from, text.data(), static_cast<GDExtensionInt>(text.size()));
	return text;
}

// Into a slot that holds an empty text or array of the engine's.
void give(const std::string& text, GDExtensionTypePtr to) {
	engine.text_free(to);
	engine.string_new(to, text.c_str());
}
void give(const std::vector<double>& numbers, GDExtensionTypePtr to) {
	const int64_t size = static_cast<int64_t>(numbers.size());
	int64_t result = 0;
	const GDExtensionConstTypePtr arguments[] = { &size };
	engine.wides_resize(to, arguments, &result, 1);
	if (size > 0) {
		std::memcpy(engine.wide_at(to, 0), numbers.data(), numbers.size() * sizeof(double));
	}
}
void give(const std::vector<float>& numbers, GDExtensionTypePtr to) {
	const int64_t size = static_cast<int64_t>(numbers.size());
	int64_t result = 0;
	const GDExtensionConstTypePtr arguments[] = { &size };
	engine.reals_resize(to, arguments, &result, 1);
	if (size > 0) {
		std::memcpy(engine.real_at(to, 0), numbers.data(), numbers.size() * sizeof(float));
	}
}

std::string set(LiveBody& live, const std::string& name, double value) {
	if (name == "simulate") {
		live.simulate = value != 0.0;
	} else if (name == "show_points") {
		live.show_points = value != 0.0;
	} else if (name == "wearer_hips") {
		live.wearer_hips = value;
	} else if (name == "wearer_neck") {
		live.wearer_neck = value;
	} else if (name == "threaded") {
		live.stop();
		live.threaded = value != 0.0;
	} else if (name == "budget_seconds") {
		live.budget_seconds = value;
	} else if (name == "error_most") {
		live.error_most = value;
	} else if (name == "error_mean") {
		live.error_mean = value;
	} else if (name == "silence") {
		live.body.silence = value != 0.0;
	} else if (name == "swap_sides") {
		live.body.swap_sides = value != 0.0;
	} else {
		return "no such setting: " + name;
	}
	return "";
}

std::vector<double> status(LiveBody& live) {
	const live_muscles::Status now = live.status();
	const double weight = live.body.model == nullptr ? 1.0 : mj_getTotalmass(live.body.model) * 9.81;
	const live_muscles::TickReport& last = now.last;
	return { static_cast<double>(now.shown), now.tick_mean, now.tick_most, static_cast<double>(now.ticks), static_cast<double>(now.late),
		static_cast<double>(now.given_up), last.root_force, last.root_force / weight, last.root_torque, last.wanted_torque,
		last.missing_torque, last.joint_error, last.joint_error_most, last.mean_activation, last.floor_force / weight,
		static_cast<double>(last.saturated), static_cast<double>(now.set_down) };
}

void call_typed(void* method, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr* arguments, GDExtensionTypePtr result) {
	LiveBody& live = *static_cast<LiveBody*>(instance);
	switch (static_cast<Which>(reinterpret_cast<intptr_t>(method))) {
	case OPEN:
		give(live.open(bytes_of(arguments[0]), bytes_of(arguments[1]), bytes_of(arguments[2])), result);
		break;
	case SET:
		give(set(live, text_of(arguments[0]), *static_cast<const double*>(arguments[1])), result);
		break;
	case FOLLOW: {
		const std::vector<double> in = wides_of(arguments[0]);
		if (in.size() != 17) {
			give(std::vector<double>(), result);
			break;
		}
		live_muscles::Played played;
		played.clip = static_cast<int>(in[0]);
		played.seconds = in[1];
		played.switched = in[2] != 0.0;
		std::copy(in.begin() + 3, in.begin() + 12, played.space);
		played.size = in[12];
		std::copy(in.begin() + 13, in.begin() + 16, played.origin);
		give(live.follow(played, in[16]), result);
		break;
	}
	case POINTS:
		give(live.points(), result);
		break;
	case SHARE:
		*static_cast<double*>(result) = live.share(*static_cast<const double*>(arguments[0]));
		break;
	case STATUS:
		give(status(live), result);
		break;
	case STOPPED:
		give(live.stopped(), result);
		break;
	case MUSCLES:
		give(live.body.model == nullptr ? std::string() : live.muscles(), result);
		break;
	case NECK_HEIGHT:
		*static_cast<double*>(result) = live.neck_height();
		break;
	}
}

void free_slot(Kind kind, Slot& slot) {
	if (kind != Kind::Real) {
		(kind == Kind::Text		   ? engine.text_free
				: kind == Kind::Bytes ? engine.bytes_free
				: kind == Kind::Reals ? engine.reals_free
									  : engine.wides_free)(slot.data);
	}
}

void call_untyped(void* method, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr* arguments, GDExtensionInt count,
	GDExtensionVariantPtr result, GDExtensionCallError* error) {
	const Method& called = METHODS[reinterpret_cast<intptr_t>(method)];
	const GDExtensionInt expected = static_cast<GDExtensionInt>(called.takes.size());
	if (count != expected) {
		error->error = count < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
		error->expected = static_cast<int32_t>(expected);
		return;
	}
	Slot slots[3];
	GDExtensionConstTypePtr typed[3] = {};
	for (size_t index = 0; index < called.takes.size(); index++) {
		const Kind kind = called.takes[index];
		(kind == Kind::Text			 ? engine.to_text
				: kind == Kind::Bytes ? engine.to_bytes
				: kind == Kind::Real  ? engine.to_real
									  : engine.to_wides)(slots[index].data, const_cast<GDExtensionVariantPtr>(arguments[index]));
		typed[index] = slots[index].data;
	}
	Slot answer;
	if (called.gives == Kind::Text) {
		engine.string_new(answer.data, "");
	} else if (called.gives != Kind::Real) {
		(called.gives == Kind::Reals ? engine.reals_new : engine.wides_new)(answer.data, nullptr);
	}
	call_typed(method, instance, typed, answer.data);
	(called.gives == Kind::Text			 ? engine.from_text
			: called.gives == Kind::Real  ? engine.from_real
			: called.gives == Kind::Reals ? engine.from_reals
										  : engine.from_wides)(result, answer.data);
	free_slot(called.gives, answer);
	for (size_t index = 0; index < called.takes.size(); index++) {
		free_slot(called.takes[index], slots[index]);
	}
}

GDExtensionObjectPtr create(void*, GDExtensionBool) {
	static const Name parent("RefCounted"), own("LiveMuscles");
	const GDExtensionObjectPtr object = engine.construct(&parent.data);
	engine.set_instance(object, &own.data, new LiveBody);
	return object;
}
void destroy(void*, GDExtensionClassInstancePtr instance) {
	delete static_cast<LiveBody*>(instance);
}

void add_method(intptr_t which) {
	static const Name own("LiveMuscles"), nothing("");
	static const Text no_hint("");
	const Method& method = METHODS[which];
	const Name method_name(method.name);
	static const Name labels[] = { Name("first"), Name("second"), Name("third") };
	std::vector<GDExtensionPropertyInfo> arguments;
	const std::vector<GDExtensionClassMethodArgumentMetadata> notes(method.takes.size(), GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
	constexpr uint32_t USAGE_DEFAULT = 6; // stored and shown
	for (size_t index = 0; index < method.takes.size(); index++) {
		arguments.push_back({ engine_type(method.takes[index]), const_cast<void**>(&labels[index].data), const_cast<void**>(&nothing.data), 0,
			const_cast<void**>(&no_hint.data), USAGE_DEFAULT });
	}
	GDExtensionPropertyInfo returns = { engine_type(method.gives), const_cast<void**>(&nothing.data), const_cast<void**>(&nothing.data), 0,
		const_cast<void**>(&no_hint.data), USAGE_DEFAULT };
	GDExtensionClassMethodInfo info{};
	info.name = const_cast<void**>(&method_name.data);
	info.method_userdata = reinterpret_cast<void*>(which);
	info.call_func = call_untyped;
	info.ptrcall_func = call_typed;
	info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
	info.has_return_value = true;
	info.return_value_info = &returns;
	info.argument_count = static_cast<uint32_t>(method.takes.size());
	info.arguments_info = arguments.data();
	info.arguments_metadata = const_cast<GDExtensionClassMethodArgumentMetadata*>(notes.data());
	engine.register_method(engine.library, &own.data, &info);
}

void initialize(void*, GDExtensionInitializationLevel level) {
	if (level != GDEXTENSION_INITIALIZATION_SCENE) {
		return;
	}
	static const Name own("LiveMuscles"), parent("RefCounted");
	GDExtensionClassCreationInfo4 info{};
	info.is_exposed = true;
	info.create_instance_func = create;
	info.free_instance_func = destroy;
	engine.register_class(engine.library, &own.data, &parent.data, &info);
	for (intptr_t which = 0; which < static_cast<intptr_t>(sizeof(METHODS) / sizeof(METHODS[0])); which++) {
		add_method(which);
	}
}
void deinitialize(void*, GDExtensionInitializationLevel level) {
	if (level == GDEXTENSION_INITIALIZATION_SCENE) {
		static const Name own("LiveMuscles");
		engine.unregister_class(engine.library, &own.data);
	}
}

template <class Function>
void find(GDExtensionInterfaceGetProcAddress address, const char* name, Function& function) {
	function = reinterpret_cast<Function>(address(name));
}

} // namespace

extern "C"
#ifdef _WIN32
	__declspec(dllexport)
#else
	__attribute__((visibility("default")))
#endif
	GDExtensionBool
	live_muscles_begin(GDExtensionInterfaceGetProcAddress address, GDExtensionClassLibraryPtr library, GDExtensionInitialization* out) {
	engine.library = library;
	find(address, "string_name_new_with_latin1_chars", engine.name_new);
	find(address, "string_new_with_latin1_chars", engine.string_new);
	find(address, "string_to_utf8_chars", engine.string_read);
	find(address, "classdb_register_extension_class4", engine.register_class);
	find(address, "classdb_unregister_extension_class", engine.unregister_class);
	find(address, "classdb_register_extension_class_method", engine.register_method);
	find(address, "classdb_construct_object2", engine.construct);
	find(address, "object_set_instance", engine.set_instance);
	find(address, "packed_byte_array_operator_index_const", engine.byte_of);
	find(address, "packed_float32_array_operator_index", engine.real_at);
	find(address, "packed_float64_array_operator_index_const", engine.wide_of);
	find(address, "packed_float64_array_operator_index", engine.wide_at);
	GDExtensionInterfaceVariantGetPtrBuiltinMethod built_in;
	GDExtensionInterfaceVariantGetPtrConstructor constructor;
	GDExtensionInterfaceVariantGetPtrDestructor destructor;
	GDExtensionInterfaceGetVariantFromTypeConstructor from_type;
	GDExtensionInterfaceGetVariantToTypeConstructor to_type;
	find(address, "variant_get_ptr_builtin_method", built_in);
	find(address, "variant_get_ptr_constructor", constructor);
	find(address, "variant_get_ptr_destructor", destructor);
	find(address, "get_variant_from_type_constructor", from_type);
	find(address, "get_variant_to_type_constructor", to_type);
	const Name size("size"), resize("resize");
	// The numbers are the engine's own, from its extension_api.json: they name the signature that is called.
	constexpr GDExtensionInt SIZE_SIGNATURE = 3173160232, RESIZE_SIGNATURE = 848867239;
	engine.bytes_size = built_in(engine_type(Kind::Bytes), &size.data, SIZE_SIGNATURE);
	engine.wides_size = built_in(engine_type(Kind::Wides), &size.data, SIZE_SIGNATURE);
	engine.reals_resize = built_in(engine_type(Kind::Reals), &resize.data, RESIZE_SIGNATURE);
	engine.wides_resize = built_in(engine_type(Kind::Wides), &resize.data, RESIZE_SIGNATURE);
	engine.reals_new = constructor(engine_type(Kind::Reals), 0);
	engine.wides_new = constructor(engine_type(Kind::Wides), 0);
	engine.text_free = destructor(engine_type(Kind::Text));
	engine.bytes_free = destructor(engine_type(Kind::Bytes));
	engine.reals_free = destructor(engine_type(Kind::Reals));
	engine.wides_free = destructor(engine_type(Kind::Wides));
	engine.from_text = from_type(engine_type(Kind::Text));
	engine.from_real = from_type(engine_type(Kind::Real));
	engine.from_reals = from_type(engine_type(Kind::Reals));
	engine.from_wides = from_type(engine_type(Kind::Wides));
	engine.to_text = to_type(engine_type(Kind::Text));
	engine.to_bytes = to_type(engine_type(Kind::Bytes));
	engine.to_real = to_type(engine_type(Kind::Real));
	engine.to_wides = to_type(engine_type(Kind::Wides));
	out->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
	out->initialize = initialize;
	out->deinitialize = deinitialize;
	return engine.name_new != nullptr && engine.register_class != nullptr && engine.wides_resize != nullptr;
}
