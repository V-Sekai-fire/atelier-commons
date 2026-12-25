// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// Motion matching in the client: guest/mm/main.cpp and src/mm_core.hpp of V-Sekai-fire/interactor-motion-matching-guest
// (MIT), compiled as they are, behind one class of the engine. Its functions keep the guest's names, so that the
// guest itself can stand in for this class on an engine with a sandbox. It talks to the engine through the engine's own
// C interface (gdextension_interface.h).
//
// A MotionMatching is one person: a controller. The database is one for the program, as it is one for a guest: load
// it once, with any of them. All of them are called from one thread.
//
// These functions are not the guest's:
//   mm_load_clips(bytes)    the clips of a file of clips.hpp, each through mm_add_clip
//   mm_pose(clip, time)     where the joints of clips.hpp are in the clip's own space: 12 numbers a joint, the rotation
//                           by rows and then the place, and then the heights of a planted ankle and of a planted toe
//   legs_weights(...)       what the matcher's scoring weighs (mm::Settings), between mm_load_clips and mm_bake
//   legs_rest(numbers)      the avatar: for every bone of walking_legs.hpp Bone whether it is there, its place at rest in
//                           the skeleton (12), the one of these bones above it or -1, and the place at rest of its own
//                           parent in the skeleton (12); then the joints' ranges: knee, ankle up, ankle down, toe;
//                           then for each foot how far the ankle is over the sole and before the heel, or 0, 0
//   shoe_points(vertices, bones, weights, binds)  of a skinned surface, the vertices that a foot or toe bone moves
//                           most: for each its bind and its place at rest in the skeleton (3). binds: for each bind of
//                           the skin whether it is such a bone, and what takes the mesh to the skeleton at rest (12)
//   legs_match(frame)       the first step, for one drawn frame. frame: seconds, the head bone's place (3), the way the
//                           head faces, the floor's height, whether the person was put
//                           elsewhere, the skeleton's turn by rows (9) and its place (3), its size, whether feet are planted, and
//                           walker.hpp Level.
//                           Gives: clip, seconds, switched, the clip's place in the world: its turn by rows (9), its
//                           size and its origin (3); the point the body stands over (3), the way it faces, crouched, moving, and whether a
//                           step is due, for which another pose may be given
//   legs_fit(parts)         the third, with the clip's own pose when parts is empty, else with those 12 numbers a part in
//                           the world and the two heights. Gives: for every bone its pose against its parent (12 numbers),
//                           then for each foot its ankle's place (3), the way it points, whether it is planted, and
//                           where the part of the sole it stands on is (3); then how far the pelvis was held up by a knee, whether the plain stand is
//                           shown, the seconds stood still, matched and plain while moving, and how often that came: in all
//                           and for each fault of walking_legs.hpp Fault
//   legs_wait()             from now on each step waits for the matcher, for a test to be the same every time
#include "api.hpp"
#include "gdextension_interface.h"
#include <cstring>
#include <memory>
// Its main registers its functions and gives nothing back.
#define main() declared_by_the_guest(); void register_guest()
#include "guest/mm/main.cpp"
#undef main
#include "walker.hpp"

namespace
{
Variant mm_load_clips(PackedArray<uint8_t> bytes)
{
    std::vector<walk_clips::Clip> clips = walk_clips::read(bytes.elements.data(), bytes.elements.size());
    if (clips.empty())
        return Variant(String("FAIL not a file of clips"));
    walking_legs::matcher.end();
    mm_clear();
    std::string names;
    for (const char* name : walk_clips::joint_names)
        names += std::string(name) + "\n";
    const std::vector<int32_t> parents(walk_clips::joint_parents, walk_clips::joint_parents + walk_clips::JOINTS);
    for (const walk_clips::Clip& clip : clips)
        mm_add_clip(String(clip.name), String(names), PackedArray<int32_t>(parents), PackedArray<float>(clip.transforms), clip.rate, clip.loop);
    walking_legs::loaded = std::move(clips);
    return Variant(String("LOADED clips " + std::to_string(walking_legs::loaded.size())));
}

Variant legs_weights(double place, double facing, double bones, double bone_speeds, double margin)
{
    mm::Settings& settings = g_db.settings;
    settings.w_traj_pos = (float)place;
    settings.w_traj_facing = (float)facing;
    settings.w_bone_pos = (float)bones;
    settings.w_bone_vel = (float)bone_speeds;
    settings.switch_margin = (float)margin;
    return Variant(String("WEIGHTS"));
}

Variant mm_pose(int64_t clip, double time)
{
    std::vector<float> out;
    if (clip >= 0 && (size_t)clip < walking_legs::loaded.size())
    {
        const walk_clips::Clip& from = walking_legs::loaded[(size_t)clip];
        out.resize(walk_clips::JOINTS * 12 + 2);
        walk_clips::pose_at(from, (float)time, out.data());
        out[walk_clips::JOINTS * 12] = from.ankle_height;
        out[walk_clips::JOINTS * 12 + 1] = from.toe_height;
    }
    return Variant(PackedArray<float>(std::move(out)));
}

// The person whose call is running: the engine's functions of a class are plain functions here, as the guest's are.
walking_legs::Person* of_call = nullptr;

walking_legs::Place place_of(const double* from)
{
    walking_legs::Place place;
    std::copy(from, from + 9, place.turn.m);
    place.at = {from[9], from[10], from[11]};
    return place;
}
void append(std::vector<double>& to, walking_legs::Vector v) { to.insert(to.end(), {v.x, v.y, v.z}); }
void append(std::vector<double>& to, const walking_legs::Turn& t) { to.insert(to.end(), t.m, t.m + 9); }

Variant shoe_points(PackedArray<uint8_t> vertices, PackedArray<int32_t> bones, PackedArray<float> weights, PackedArray<double> binds)
{
    using namespace walking_legs;
    const size_t each = binds.elements.size() / 13;
    // The engine is built with either size of real number.
    const size_t eight = vertices.elements.size() / 24;
    std::vector<double> found;
    if (weights.elements.empty() || bones.elements.size() != weights.elements.size())
        return Variant(PackedArray<double>(found));
    for (const bool wide : {true, false})
    {
        const size_t count = wide ? eight : vertices.elements.size() / 12;
        const size_t influences = count == 0 ? 0 : weights.elements.size() / count;
        if (count == 0 || count * influences != weights.elements.size() || (influences != 4 && influences != 8))
            continue;
        for (size_t vertex = 0; vertex < count; vertex++)
        {
            size_t most = vertex * influences;
            for (size_t k = most; k < (vertex + 1) * influences; k++)
                if (weights.elements[k] > weights.elements[most])
                    most = k;
            const size_t bind = (size_t)bones.elements[most];
            if (bind >= each || binds.elements[bind * 13] == 0)
                continue;
            double at[3];
            for (int axis = 0; axis < 3; axis++)
            {
                float narrow;
                const uint8_t* from = vertices.elements.data() + (vertex * 3 + axis) * (wide ? 8 : 4);
                if (wide)
                    std::memcpy(&at[axis], from, 8);
                else
                {
                    std::memcpy(&narrow, from, 4);
                    at[axis] = narrow;
                }
            }
            const double* to = &binds.elements[bind * 13 + 1];
            found.push_back((double)bind);
            for (int row = 0; row < 3; row++)
                found.push_back(to[row * 3] * at[0] + to[row * 3 + 1] * at[1] + to[row * 3 + 2] * at[2] + to[9 + row]);
        }
        break;
    }
    return Variant(PackedArray<double>(found));
}

Variant legs_rest(PackedArray<double> numbers)
{
    using namespace walking_legs;
    const std::vector<double>& in = numbers.elements;
    if (in.size() != BONES * 26 + 20)
        return Variant(String("FAIL a rest of " + std::to_string(in.size()) + " numbers"));
    matcher.wait_for(*of_call);
    Avatar avatar;
    for (int bone = 0; bone < BONES; bone++)
    {
        const double* from = &in[(size_t)bone * 26];
        Avatar::Rest& rest = avatar.bones[bone];
        rest.there = from[0] != 0;
        rest.place = place_of(from + 1);
        rest.above = (int)from[13];
        const Place parent = place_of(from + 14);
        if (rest.there && (rest.above >= bone || (rest.above >= 0 && !avatar.bones[rest.above].there)))
            return Variant(String("FAIL a bone before the one above it"));
        rest.between = rest.above < 0 ? parent : inverse(avatar.bones[rest.above].place) * parent;
    }
    const double* ranges = &in[BONES * 26];
    avatar.knee_most = ranges[0];
    avatar.ankle_up_most = ranges[1];
    avatar.ankle_down_most = ranges[2];
    avatar.toe_most = ranges[3];
    for (int side = 0; side < 2; side++)
    {
        avatar.ankle_over_sole[side] = ranges[4 + 4 * side];
        avatar.heel_back[side] = ranges[5 + 4 * side];
        avatar.tip_ahead[side] = ranges[6 + 4 * side];
        avatar.stiff[side] = ranges[7 + 4 * side] != 0;
        avatar.shoulder[side] = {ranges[12 + 4 * side], ranges[13 + 4 * side], ranges[14 + 4 * side]};
        avatar.arm[side] = ranges[15 + 4 * side];
    }
    of_call->avatar = avatar;
    return Variant(String("LEGS"));
}

Variant legs_match(PackedArray<double> frame_numbers)
{
    using namespace walking_legs;
    const std::vector<double>& in = frame_numbers.elements;
    Person& person = *of_call;
    if (in.size() != 27)
        return Variant(PackedArray<double>({}));
    const Seen now{{in[1], in[2], in[3]}, in[4], in[5], place_of(&in[7])};
    // An avatar is worn by one person after another: nothing of the last one stays.
    if (in[26] >= 0 && (int64_t)in[26] != person.number)
    {
        matcher.wait_for(person);
        const Avatar avatar = person.avatar;
        const bool waits = person.waits;
        person = Person();
        person.avatar = avatar;
        person.waits = waits;
        person.number = (int64_t)in[26];
        person.turn = (int)(person.number % 24);
    }
    person.size = in[19];
    person.fit.planting = in[20] != 0;
    person.level = std::clamp((int)in[21], (int)NEAR, (int)FAR);
    std::vector<double> out;
    if (!advance(person, now, in[0], in[6] != 0, person.avatar.bones[NECK].place.at.y * person.size, {in[22], in[23], in[24]}, in[25]))
        return Variant(PackedArray<double>(out));
    out = {(double)person.clip, person.time, (double)person.switched};
    append(out, person.pose.space);
    out.push_back(person.pose.size);
    append(out, person.pose.origin);
    append(out, person.walk.stand);
    out.insert(out.end(), {person.walk.yaw, (double)person.walk.crouched, (double)person.walk.moving, (double)person.pending, person.since_tick / tick_seconds});
    return Variant(PackedArray<double>(std::move(out)));
}

Variant legs_fit(PackedArray<double> parts)
{
    using namespace walking_legs;
    Person& person = *of_call;
    if (person.clip < 0)
        return Variant(PackedArray<double>({}));
    const std::vector<double>& in = parts.elements;
    if (!person.pending)
        ; // what is drawn is between two steps that are done
    else if (in.size() == walk_clips::JOINTS * 12 + 2)
    {
        person.pose = Pose();
        for (int part = 0; part < walk_clips::JOINTS; part++)
            person.pose.parts[part] = place_of(&in[(size_t)part * 12]);
        person.pose.ankle_height = in[walk_clips::JOINTS * 12];
        person.pose.toe_height = in[walk_clips::JOINTS * 12 + 1];
    }
    else
        take_clip_pose(person);
    fit_pending(person);
    person.fit.show(person.avatar, person.seen.skeleton, person.size, person.seen.floor, person.drawn_seconds, person.since_tick / tick_seconds);
    std::vector<double> out;
    out.reserve(BONES * 12 + 17);
    for (const Place& bone : person.fit.out)
    {
        append(out, bone.turn);
        append(out, bone.at);
    }
    for (int side = 0; side < 2; side++)
    {
        const Foot& foot = person.fit.shown[side];
        Fit::Sole sole;
        Fit::sole(person.avatar, side, person.size, foot.yaw, foot.pitch, sole);
        append(out, foot.ankle);
        out.insert(out.end(), {foot.yaw, (double)foot.planted});
        append(out, foot.ankle + sole[Fit::lowest(sole)]);
        out.push_back((double)person.fit.latest.feet[side].turned_at);
    }
    for (int side = 0; side < 2; side++)
    {
        Place hand;
        out.push_back((double)hand_shown(person, side, hand));
        append(out, hand.turn);
        append(out, hand.at);
    }
    out.push_back(person.fit.shown_lift);
    const Fit& fit = person.fit;
    out.insert(out.end(), {(double)fit.plain, fit.still_seconds, fit.matched_seconds, fit.plain_seconds, (double)fit.plain_begins});
    out.insert(out.end(), fit.faults, fit.faults + FAULTS);
    out.insert(out.end(), fit.fault_frames, fit.fault_frames + FAULTS);
    return Variant(PackedArray<double>(std::move(out)));
}

Variant legs_wait()
{
    of_call->waits = true;
    return Variant(String("WAITS"));
}

struct Engine
{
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
    GDExtensionInterfacePackedInt32ArrayOperatorIndexConst integer_of;
    GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst real_of;
    GDExtensionInterfacePackedFloat32ArrayOperatorIndex real_at;
    GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst wide_of;
    GDExtensionInterfacePackedFloat64ArrayOperatorIndex wide_at;
    GDExtensionPtrBuiltInMethod bytes_size, integers_size, reals_size, reals_resize, wides_size, wides_resize;
    GDExtensionPtrConstructor reals_new, wides_new;
    GDExtensionPtrDestructor text_free, bytes_free, integers_free, reals_free, wides_free;
    GDExtensionVariantFromTypeConstructorFunc from_text, from_reals, from_wides;
    GDExtensionTypeFromVariantConstructorFunc to_integer, to_real, to_text, to_bytes, to_integers, to_reals, to_wides;
} engine;

// Names and texts live as long as the program: the engine keeps none of ours.
struct Name
{
    void* data = nullptr;
    explicit Name(const char* text) { engine.name_new(&data, text, true); }
};
struct Text
{
    void* data = nullptr;
    explicit Text(const char* text) { engine.string_new(&data, text); }
};

GDExtensionVariantType engine_type(Value::Kind kind)
{
    switch (kind)
    {
    case Value::INTEGER: return GDEXTENSION_VARIANT_TYPE_INT;
    case Value::REAL: return GDEXTENSION_VARIANT_TYPE_FLOAT;
    case Value::TEXT: return GDEXTENSION_VARIANT_TYPE_STRING;
    case Value::BYTES: return GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
    case Value::INTEGERS: return GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY;
    case Value::REALS: return GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT32_ARRAY;
    case Value::WIDE_REALS: return GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
    case Value::NOTHING: break;
    }
    return GDEXTENSION_VARIANT_TYPE_NIL;
}

template <class Element, class Read>
std::vector<Element> elements_of(GDExtensionConstTypePtr array, GDExtensionPtrBuiltInMethod size_of, Read read)
{
    int64_t size = 0;
    size_of(const_cast<GDExtensionTypePtr>(array), nullptr, &size, 0);
    if (size <= 0)
        return {};
    const Element* first = reinterpret_cast<const Element*>(read(array, 0));
    return std::vector<Element>(first, first + size);
}

Value read_typed(Value::Kind kind, GDExtensionConstTypePtr from)
{
    Value value;
    value.kind = kind;
    switch (kind)
    {
    case Value::INTEGER: value.integer = *static_cast<const int64_t*>(from); break;
    case Value::REAL: value.real = *static_cast<const double*>(from); break;
    case Value::TEXT:
        value.text.resize((size_t)engine.string_read(from, nullptr, 0));
        engine.string_read(from, value.text.data(), (GDExtensionInt)value.text.size());
        break;
    case Value::BYTES: value.bytes = elements_of<uint8_t>(from, engine.bytes_size, engine.byte_of); break;
    case Value::INTEGERS: value.integers = elements_of<int32_t>(from, engine.integers_size, engine.integer_of); break;
    case Value::REALS: value.reals = elements_of<float>(from, engine.reals_size, engine.real_of); break;
    case Value::WIDE_REALS: value.wide_reals = elements_of<double>(from, engine.wides_size, engine.wide_of); break;
    case Value::NOTHING: break;
    }
    return value;
}

// Into a place that holds an empty text or array of the engine's.
void write_typed(const Value& value, GDExtensionTypePtr to)
{
    if (value.kind == Value::TEXT)
    {
        engine.text_free(to);
        engine.string_new(to, value.text.c_str());
        return;
    }
    const bool wide = value.kind == Value::WIDE_REALS;
    const int64_t size = (int64_t)(wide ? value.wide_reals.size() : value.reals.size());
    int64_t result = 0;
    const GDExtensionConstTypePtr arguments[] = {&size};
    (wide ? engine.wides_resize : engine.reals_resize)(to, arguments, &result, 1);
    if (size > 0 && wide)
        std::memcpy(engine.wide_at(to, 0), value.wide_reals.data(), value.wide_reals.size() * sizeof(double));
    else if (size > 0)
        std::memcpy(engine.real_at(to, 0), value.reals.data(), value.reals.size() * sizeof(float));
}

Value run(void* method, GDExtensionClassInstancePtr instance, std::vector<Value>& arguments)
{
    walking_legs::Person& person = *static_cast<walking_legs::Person*>(instance);
    const Call& call = *static_cast<const Call*>(method);
    Value value;
    if (std::strncmp(call.name, "legs_", 5) == 0 || std::strcmp(call.name, "mm_load_clips") == 0)
    {
        of_call = &person;
        value = call.run(arguments);
        of_call = nullptr;
    }
    else
        walking_legs::matcher.as(person, [&] { value = call.run(arguments); });
    return value;
}

void call_typed(void* method, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr* arguments, GDExtensionTypePtr result)
{
    const Call& call = *static_cast<const Call*>(method);
    std::vector<Value> values;
    for (size_t k = 0; k < call.takes.size(); k++)
        values.push_back(read_typed(call.takes[k], arguments[k]));
    write_typed(run(method, instance, values), result);
}

void call_untyped(void* method, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr* arguments, GDExtensionInt count,
    GDExtensionVariantPtr result, GDExtensionCallError* error)
{
    const Call& call = *static_cast<const Call*>(method);
    const GDExtensionInt expected = (GDExtensionInt)call.takes.size();
    if (count != expected)
    {
        error->error = count < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = (int32_t)expected;
        return;
    }
    std::vector<Value> values;
    for (GDExtensionInt k = 0; k < count; k++)
    {
        const Value::Kind kind = call.takes[(size_t)k];
        alignas(8) unsigned char typed[16] = {};
        const GDExtensionVariantPtr from = const_cast<GDExtensionVariantPtr>(arguments[k]);
        const GDExtensionTypeFromVariantConstructorFunc converts[] = {nullptr, engine.to_integer, engine.to_real, engine.to_text, engine.to_bytes,
            engine.to_integers, engine.to_reals, engine.to_wides};
        const GDExtensionPtrDestructor frees[] = {nullptr, nullptr, nullptr, engine.text_free, engine.bytes_free, engine.integers_free, engine.reals_free, engine.wides_free};
        converts[kind](typed, from);
        values.push_back(read_typed(kind, typed));
        if (frees[kind] != nullptr)
            frees[kind](typed);
    }
    const Value value = run(method, instance, values);
    alignas(8) unsigned char typed[16] = {};
    if (value.kind == Value::TEXT)
        engine.string_new(typed, "");
    else
        (value.kind == Value::REALS ? engine.reals_new : engine.wides_new)(typed, nullptr);
    write_typed(value, typed);
    (value.kind == Value::TEXT ? engine.from_text : value.kind == Value::REALS ? engine.from_reals : engine.from_wides)(result, typed);
    (value.kind == Value::TEXT ? engine.text_free : value.kind == Value::REALS ? engine.reals_free : engine.wides_free)(typed);
}

GDExtensionObjectPtr create(void*, GDExtensionBool)
{
    static const Name parent("RefCounted"), own("MotionMatching");
    const GDExtensionObjectPtr object = engine.construct(&parent.data);
    static int people = 0;
    walking_legs::Person* person = new walking_legs::Person;
    person->turn = people++;
    engine.set_instance(object, &own.data, person);
    return object;
}
void destroy(void*, GDExtensionClassInstancePtr instance)
{
    walking_legs::Person* person = static_cast<walking_legs::Person*>(instance);
    walking_legs::matcher.wait_for(*person);
    delete person;
}

void add_method(const Call& call)
{
    static const Name own("MotionMatching"), nothing("");
    static const Text no_hint("");
    const Name method_name(call.name);
    std::vector<std::unique_ptr<Name>> names;
    std::vector<GDExtensionPropertyInfo> arguments;
    std::vector<GDExtensionClassMethodArgumentMetadata> notes(call.takes.size(), GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
    const auto describe = [&](Value::Kind kind, const std::string& text) {
        names.push_back(std::make_unique<Name>(text.c_str()));
        // 6: stored and shown, the engine's default usage.
        return GDExtensionPropertyInfo{engine_type(kind), &names.back()->data, const_cast<void**>(&nothing.data), 0, const_cast<void**>(&no_hint.data), 6};
    };
    for (size_t k = 0; k < call.takes.size(); k++)
        arguments.push_back(describe(call.takes[k], "argument_" + std::to_string(k)));
    GDExtensionPropertyInfo returns = describe(call.gives, "");
    GDExtensionClassMethodInfo info{};
    info.name = const_cast<void**>(&method_name.data);
    info.method_userdata = const_cast<Call*>(&call);
    info.call_func = call_untyped;
    info.ptrcall_func = call_typed;
    info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
    info.has_return_value = true;
    info.return_value_info = &returns;
    info.argument_count = (uint32_t)call.takes.size();
    info.arguments_info = arguments.data();
    info.arguments_metadata = notes.data();
    engine.register_method(engine.library, &own.data, &info);
}

void initialize(void*, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE)
        return;
    static const Name own("MotionMatching"), parent("RefCounted");
    GDExtensionClassCreationInfo4 info{};
    info.is_exposed = true;
    info.create_instance_func = create;
    info.free_instance_func = destroy;
    engine.register_class(engine.library, &own.data, &parent.data, &info);
    if (calls.empty())
    {
        register_guest();
        ADD_API_FUNCTION(mm_load_clips, "String", "PackedByteArray bytes", "");
        ADD_API_FUNCTION(mm_pose, "PackedFloat32Array", "int clip, float time", "");
        ADD_API_FUNCTION(legs_weights, "String", "float place, float facing, float bones, float bone_speeds, float margin", "");
        ADD_API_FUNCTION(legs_rest, "String", "PackedFloat64Array numbers", "");
        ADD_API_FUNCTION(shoe_points, "PackedFloat64Array", "PackedByteArray vertices, PackedInt32Array bones, PackedFloat32Array weights, PackedFloat64Array binds", "");
        ADD_API_FUNCTION(legs_match, "PackedFloat64Array", "PackedFloat64Array frame", "");
        ADD_API_FUNCTION(legs_fit, "PackedFloat64Array", "PackedFloat64Array parts", "");
        ADD_API_FUNCTION(legs_wait, "String", "", "");
    }
    for (const Call& call : calls)
        add_method(call);
}
void deinitialize(void*, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE)
        return;
    walking_legs::matcher.end();
    static const Name own("MotionMatching");
    engine.unregister_class(engine.library, &own.data);
}
} // namespace

extern "C"
#ifdef _WIN32
    __declspec(dllexport)
#else
    __attribute__((visibility("default")))
#endif
    GDExtensionBool motion_matching_begin(GDExtensionInterfaceGetProcAddress address, GDExtensionClassLibraryPtr library, GDExtensionInitialization* out)
{
#define FIND(field, type, name) engine.field = reinterpret_cast<type>(address(name))
    engine.library = library;
    FIND(name_new, GDExtensionInterfaceStringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars");
    FIND(string_new, GDExtensionInterfaceStringNewWithLatin1Chars, "string_new_with_latin1_chars");
    FIND(string_read, GDExtensionInterfaceStringToUtf8Chars, "string_to_utf8_chars");
    FIND(register_class, GDExtensionInterfaceClassdbRegisterExtensionClass4, "classdb_register_extension_class4");
    FIND(unregister_class, GDExtensionInterfaceClassdbUnregisterExtensionClass, "classdb_unregister_extension_class");
    FIND(register_method, GDExtensionInterfaceClassdbRegisterExtensionClassMethod, "classdb_register_extension_class_method");
    FIND(construct, GDExtensionInterfaceClassdbConstructObject2, "classdb_construct_object2");
    FIND(set_instance, GDExtensionInterfaceObjectSetInstance, "object_set_instance");
    FIND(byte_of, GDExtensionInterfacePackedByteArrayOperatorIndexConst, "packed_byte_array_operator_index_const");
    FIND(integer_of, GDExtensionInterfacePackedInt32ArrayOperatorIndexConst, "packed_int32_array_operator_index_const");
    FIND(real_of, GDExtensionInterfacePackedFloat32ArrayOperatorIndexConst, "packed_float32_array_operator_index_const");
    FIND(real_at, GDExtensionInterfacePackedFloat32ArrayOperatorIndex, "packed_float32_array_operator_index");
    FIND(wide_of, GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst, "packed_float64_array_operator_index_const");
    FIND(wide_at, GDExtensionInterfacePackedFloat64ArrayOperatorIndex, "packed_float64_array_operator_index");
#undef FIND
    const GDExtensionInterfaceVariantGetPtrBuiltinMethod built_in =
        reinterpret_cast<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(address("variant_get_ptr_builtin_method"));
    const GDExtensionInterfaceVariantGetPtrConstructor constructor =
        reinterpret_cast<GDExtensionInterfaceVariantGetPtrConstructor>(address("variant_get_ptr_constructor"));
    const GDExtensionInterfaceVariantGetPtrDestructor destructor =
        reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(address("variant_get_ptr_destructor"));
    const GDExtensionInterfaceGetVariantFromTypeConstructor from_type =
        reinterpret_cast<GDExtensionInterfaceGetVariantFromTypeConstructor>(address("get_variant_from_type_constructor"));
    const GDExtensionInterfaceGetVariantToTypeConstructor to_type =
        reinterpret_cast<GDExtensionInterfaceGetVariantToTypeConstructor>(address("get_variant_to_type_constructor"));
    const Name size("size"), resize("resize");
    // The numbers are the engine's own, from its extension_api.json: they name the signature that is called.
    engine.bytes_size = built_in(engine_type(Value::BYTES), &size.data, 3173160232);
    engine.integers_size = built_in(engine_type(Value::INTEGERS), &size.data, 3173160232);
    engine.reals_size = built_in(engine_type(Value::REALS), &size.data, 3173160232);
    engine.wides_size = built_in(engine_type(Value::WIDE_REALS), &size.data, 3173160232);
    engine.reals_resize = built_in(engine_type(Value::REALS), &resize.data, 848867239);
    engine.wides_resize = built_in(engine_type(Value::WIDE_REALS), &resize.data, 848867239);
    engine.reals_new = constructor(engine_type(Value::REALS), 0);
    engine.wides_new = constructor(engine_type(Value::WIDE_REALS), 0);
    engine.text_free = destructor(engine_type(Value::TEXT));
    engine.bytes_free = destructor(engine_type(Value::BYTES));
    engine.integers_free = destructor(engine_type(Value::INTEGERS));
    engine.reals_free = destructor(engine_type(Value::REALS));
    engine.wides_free = destructor(engine_type(Value::WIDE_REALS));
    engine.from_text = from_type(engine_type(Value::TEXT));
    engine.from_reals = from_type(engine_type(Value::REALS));
    engine.from_wides = from_type(engine_type(Value::WIDE_REALS));
    engine.to_integer = to_type(engine_type(Value::INTEGER));
    engine.to_real = to_type(engine_type(Value::REAL));
    engine.to_text = to_type(engine_type(Value::TEXT));
    engine.to_bytes = to_type(engine_type(Value::BYTES));
    engine.to_integers = to_type(engine_type(Value::INTEGERS));
    engine.to_reals = to_type(engine_type(Value::REALS));
    engine.to_wides = to_type(engine_type(Value::WIDE_REALS));
    out->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    out->initialize = initialize;
    out->deinitialize = deinitialize;
    return engine.name_new && engine.register_class && engine.reals_resize && engine.bytes_size;
}
