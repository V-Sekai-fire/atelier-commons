// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// The editor's solver in the client: the C++ that slangc makes of editor/src/physics/core, behind one class. There
// is no arithmetic of the solver here. It talks to the engine through the engine's own C interface
// (gdextension_interface.h, which the engine writes: godot --headless --dump-gdextension-interface).
//
// AvbdSolvers holds solvers, each in the memory the editor laid out (editor/src/physics/avbd.js):
//   add(integers, reals)      one solver; its bytes are copied
//   begin(bones, settings)    a frame of all of them, on the engine's worker threads. bones: 12 reals each, in the
//                             editor's order. settings: as listed in core/frame.slang
//   finished()                whether that frame is done, without waiting
//   moved()                   waits for that frame. For every output x y z and a 0, as 32-bit floats
//   bind(rest, links)         a mesh that goes with the outputs: x y z a vertex, 32-bit floats; then for each vertex
//                             the same number of pairs, an output (32-bit integer) and its weight (32-bit float)
//   draped(share)             that mesh, with this share of the last frame's motion
//   memory(solver)            waits; the reals of one solver, for comparing bits
//   milliseconds()            how long the last frame took, from begin to its last solver's end
//
// SpringChains holds the spring bones of one avatar (spring_chains.hpp), on the calling thread:
//   set_up(integers, reals)   how many joints, colliders, entries of the joints' lists of colliders, and bones that carry;
//                             then for each what set_up reads, 32-bit integers and 64-bit reals
//   frame(poses, seconds)     the bones as they are now, a turn x y z w and a place x y z each; seconds: one real
//   turns()                   for every joint its turn against the bone before it, x y z w, as 32-bit floats
// Every solver has its own memory, so the number of threads cannot change a bit.
#include "entry.cpp"
#include "gdextension_interface.h"
#include "spring_chains.hpp"
#include <atomic>
#include <chrono>
#include <cstring>
#include <memory>
#include <vector>

namespace
{
template <class Function> Function find(GDExtensionInterfaceGetProcAddress address, const char* name)
{
    return reinterpret_cast<Function>(address(name));
}

struct Engine
{
    GDExtensionClassLibraryPtr library;
    GDExtensionInterfaceStringNameNewWithLatin1Chars name_new;
    GDExtensionInterfaceStringNewWithLatin1Chars string_new;
    GDExtensionInterfaceClassdbRegisterExtensionClass4 register_class;
    GDExtensionInterfaceClassdbUnregisterExtensionClass unregister_class;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod register_method;
    GDExtensionInterfaceClassdbConstructObject2 construct;
    GDExtensionInterfaceObjectSetInstance set_instance;
    GDExtensionInterfacePackedByteArrayOperatorIndex byte_at;
    GDExtensionInterfacePackedByteArrayOperatorIndexConst byte_of;
    GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst real_of;
    GDExtensionInterfaceWorkerThreadPoolAddNativeGroupTask add_task;
    GDExtensionInterfaceObjectMethodBindPtrcall call_method;
    GDExtensionMethodBindPtr wait_for_task;
    GDExtensionInterfaceGlobalGetSingleton singleton;
    GDExtensionObjectPtr threads;
    GDExtensionPtrBuiltInMethod bytes_size, bytes_resize, reals_size;
    GDExtensionPtrConstructor bytes_new;
    GDExtensionPtrDestructor bytes_free, reals_free;
    GDExtensionVariantFromTypeConstructorFunc from_bytes, from_real, from_boolean;
    GDExtensionTypeFromVariantConstructorFunc to_bytes, to_reals, to_integer, to_real;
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
// A packed array as the engine lays it out for this pointer size.
struct Packed
{
    alignas(8) unsigned char data[16];
};

int64_t size_of_bytes(GDExtensionConstTypePtr array)
{
    int64_t size = 0;
    engine.bytes_size(const_cast<GDExtensionTypePtr>(array), nullptr, &size, 0);
    return size;
}
int64_t size_of_reals(GDExtensionConstTypePtr array)
{
    int64_t size = 0;
    engine.reals_size(const_cast<GDExtensionTypePtr>(array), nullptr, &size, 0);
    return size;
}
void resize(GDExtensionTypePtr array, int64_t size)
{
    int64_t result = 0;
    GDExtensionConstTypePtr arguments[] = {&size};
    engine.bytes_resize(array, arguments, &result, 1);
}

struct Solver
{
    std::vector<int> integers;
    std::vector<double> reals;
    const int* frame() const { return integers.data() + integers[14]; }
};

struct Solvers
{
    GDExtensionObjectPtr owner = nullptr;
    std::vector<Solver> solvers;
    int64_t task = -1;
    std::chrono::steady_clock::time_point started;
    std::atomic<double> spent{0};
    std::atomic<int> left{0}, unsolved{0};
    // The bound mesh as it goes with this share of the motion.
    std::vector<float> laid_out;
    double laid_out_share = -1;

    void wait()
    {
        if (task < 0)
            return;
        GDExtensionConstTypePtr arguments[] = {&task};
        engine.call_method(engine.wait_for_task, engine.threads, arguments, nullptr);
        task = -1;
    }
    static void solve(void* self_pointer, uint32_t index)
    {
        Solvers& self = *static_cast<Solvers*>(self_pointer);
        Solver& solver = self.solvers[index];
        solver.integers[0] = 2;
        avbd_run(solver.integers.data(), (int)solver.integers.size(), solver.reals.data(), (int)solver.reals.size());
        // Whoever is last lays the mesh out, so that the frame has only to take it.
        const bool last = self.unsolved.fetch_sub(1) == 1;
        if (last)
            self.lay_out(1);
        const double now = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - self.started).count();
        double before = self.spent.load();
        while (now > before && !self.spent.compare_exchange_weak(before, now)) {}
        self.left--;
    }

    void add(GDExtensionConstTypePtr integers, GDExtensionConstTypePtr reals)
    {
        wait();
        Solver solver;
        solver.integers.resize((size_t)size_of_bytes(integers) / sizeof(int));
        solver.reals.resize((size_t)size_of_bytes(reals) / sizeof(double));
        // A solver without a frame has nothing here to run.
        if (solver.integers.size() < 16 || solver.reals.size() < 32)
            return;
        memcpy(solver.integers.data(), engine.byte_of(integers, 0), solver.integers.size() * sizeof(int));
        memcpy(solver.reals.data(), engine.byte_of(reals, 0), solver.reals.size() * sizeof(double));
        if (solver.integers[14] < 16 || (size_t)solver.integers[14] + 15 > solver.integers.size())
            return;
        solvers.push_back(std::move(solver));
    }
    void begin(GDExtensionConstTypePtr bones, GDExtensionConstTypePtr settings)
    {
        wait();
        const int64_t bone_reals = size_of_reals(bones), setting_reals = size_of_reals(settings);
        for (Solver& solver : solvers)
        {
            const int* frame = solver.frame();
            if (bone_reals != 12 * (int64_t)frame[0] || setting_reals != 12)
                return;
            memcpy(solver.reals.data() + frame[1] + bone_reals, engine.real_of(bones, 0), (size_t)bone_reals * sizeof(double));
            memcpy(solver.reals.data() + frame[10], engine.real_of(settings, 0), 12 * sizeof(double));
        }
        if (solvers.empty())
            return;
        static const Text about("Hair on the solver");
        spent = 0;
        left = (int)solvers.size();
        unsolved = (int)solvers.size();
        started = std::chrono::steady_clock::now();
        task = engine.add_task(engine.threads, solve, this, (int32_t)solvers.size(), -1, true, &about.data);
    }
    void moved(GDExtensionTypePtr out)
    {
        wait();
        int64_t outputs = 0;
        for (const Solver& solver : solvers)
            outputs += solver.frame()[7];
        resize(out, outputs * 4 * (int64_t)sizeof(float));
        if (!outputs)
            return;
        float* to = reinterpret_cast<float*>(engine.byte_at(out, 0));
        for (const Solver& solver : solvers)
        {
            const int* frame = solver.frame();
            const double* from = solver.reals.data() + frame[9] + solver.integers[1] + frame[7];
            for (int k = 0; k < frame[7]; k++, from += 3, to += 4)
            {
                to[0] = (float)from[0];
                to[1] = (float)from[1];
                to[2] = (float)from[2];
                to[3] = 0;
            }
        }
    }
    std::vector<float> rest, all;
    struct Link { int output; float weight; };
    std::vector<Link> links;
    void bind(GDExtensionConstTypePtr rest_bytes, GDExtensionConstTypePtr link_bytes)
    {
        rest.resize((size_t)size_of_bytes(rest_bytes) / sizeof(float));
        links.resize((size_t)size_of_bytes(link_bytes) / sizeof(Link));
        if (rest.empty() || links.empty() || links.size() % (rest.size() / 3))
        {
            rest.clear();
            links.clear();
            return;
        }
        memcpy(rest.data(), engine.byte_of(rest_bytes, 0), rest.size() * sizeof(float));
        memcpy(links.data(), engine.byte_of(link_bytes, 0), links.size() * sizeof(Link));
        laid_out_share = -1;
    }
    void draped(double share, GDExtensionTypePtr out)
    {
        wait();
        if (rest.empty())
            return;
        if (share != laid_out_share)
            lay_out(share);
        resize(out, (int64_t)(laid_out.size() * sizeof(float)));
        memcpy(engine.byte_at(out, 0), laid_out.data(), laid_out.size() * sizeof(float));
    }
    void lay_out(double share)
    {
        if (rest.empty())
            return;
        laid_out_share = share;
        all.clear();
        for (const Solver& solver : solvers)
        {
            const int* frame = solver.frame();
            const double* from = solver.reals.data() + frame[9] + solver.integers[1] + frame[7];
            for (int k = 0; k < 3 * frame[7]; k++)
                all.push_back((float)(from[k] * share));
        }
        laid_out.resize(rest.size());
        float* to = laid_out.data();
        const size_t vertices = rest.size() / 3, each = links.size() / vertices;
        for (size_t v = 0; v < vertices; v++)
        {
            float x = rest[3 * v], y = rest[3 * v + 1], z = rest[3 * v + 2];
            for (size_t k = v * each; k < (v + 1) * each; k++)
            {
                const size_t at = 3 * (size_t)links[k].output;
                if (at + 2 >= all.size())
                    continue;
                x += links[k].weight * all[at];
                y += links[k].weight * all[at + 1];
                z += links[k].weight * all[at + 2];
            }
            to[3 * v] = x;
            to[3 * v + 1] = y;
            to[3 * v + 2] = z;
        }
    }
    void memory(int64_t index, GDExtensionTypePtr out)
    {
        wait();
        if (index < 0 || index >= (int64_t)solvers.size())
            return;
        const std::vector<double>& reals = solvers[(size_t)index].reals;
        resize(out, (int64_t)(reals.size() * sizeof(double)));
        memcpy(engine.byte_at(out, 0), reals.data(), reals.size() * sizeof(double));
    }
};

struct Springs
{
    spring_chains::Chains chains;
    std::vector<spring_chains::Pose> poses;

    void set_up(GDExtensionConstTypePtr integer_bytes, GDExtensionConstTypePtr real_bytes)
    {
        chains = {};
        std::vector<int> integers((size_t)size_of_bytes(integer_bytes) / sizeof(int));
        std::vector<double> reals((size_t)size_of_bytes(real_bytes) / sizeof(double));
        if (integers.size() < 4)
            return;
        memcpy(integers.data(), engine.byte_of(integer_bytes, 0), integers.size() * sizeof(int));
        if (!reals.empty())
            memcpy(reals.data(), engine.byte_of(real_bytes, 0), reals.size() * sizeof(double));
        const size_t joints = (size_t)integers[0], colliders = (size_t)integers[1], entries = (size_t)integers[2];
        const int bones = integers[3];
        if (integers.size() != 4 + 5 * joints + colliders + entries || reals.size() != 16 * joints + 8 * colliders)
            return;
        const int* from = integers.data() + 4;
        const double* real = reals.data();
        spring_chains::Chains made;
        made.bones = bones;
        const auto known = [&](int bone) { return bone >= 0 && bone < bones; };
        for (size_t k = 0; k < joints; k++, from += 5, real += 16)
        {
            const bool good = from[0] < (int)k && (from[0] >= 0 || known(from[1])) && from[2] < bones && from[3] >= 0 && from[4] >= 0
                && (size_t)from[3] + (size_t)from[4] <= entries;
            if (!good)
                return;
            made.joints.push_back({from[0], from[1], from[2], from[3], from[4], {real[0], real[1], real[2]}, {real[3], real[4], real[5], real[6]},
                {real[7], real[8], real[9]}, real[10], real[11], real[12], {real[13], real[14], real[15]}});
        }
        for (size_t k = 0; k < colliders; k++, from++, real += 8)
        {
            if (!known(*from))
                return;
            made.colliders.push_back({*from, {real[0], real[1], real[2]}, {real[3], real[4], real[5]}, real[6], real[7]});
        }
        for (size_t k = 0; k < entries; k++, from++)
        {
            if (*from < 0 || (size_t)*from >= colliders)
                return;
            made.lists.push_back(*from);
        }
        chains = std::move(made);
    }
    void frame(GDExtensionConstTypePtr now, GDExtensionConstTypePtr seconds)
    {
        if (chains.joints.empty() || size_of_reals(now) != 7 * (int64_t)chains.bones || size_of_reals(seconds) != 1)
            return;
        const double* real = engine.real_of(now, 0);
        poses.resize((size_t)chains.bones);
        for (spring_chains::Pose& pose : poses)
        {
            pose = {{real[0], real[1], real[2], real[3]}, {real[4], real[5], real[6]}};
            real += 7;
        }
        chains.frame(poses, *engine.real_of(seconds, 0));
    }
    void turns(GDExtensionTypePtr out)
    {
        if (!chains.stands)
            return;
        resize(out, (int64_t)(chains.joints.size() * 4 * sizeof(float)));
        float* to = reinterpret_cast<float*>(engine.byte_at(out, 0));
        for (size_t k = 0; k < chains.joints.size(); k++, to += 4)
        {
            const spring_chains::Turn turn = chains.shown(k);
            to[0] = (float)turn.x;
            to[1] = (float)turn.y;
            to[2] = (float)turn.z;
            to[3] = (float)turn.w;
        }
    }
};

enum Method : intptr_t { ADD, BEGIN, MOVED, MEMORY, MILLISECONDS, FINISHED, BIND, DRAPED, SET_UP, FRAME, TURNS };

void call_typed(void* method, GDExtensionClassInstancePtr instance, const GDExtensionConstTypePtr* arguments, GDExtensionTypePtr result)
{
    if ((Method)(intptr_t)method >= SET_UP)
    {
        Springs& springs = *static_cast<Springs*>(instance);
        switch ((Method)(intptr_t)method)
        {
        case SET_UP: springs.set_up(arguments[0], arguments[1]); break;
        case FRAME: springs.frame(arguments[0], arguments[1]); break;
        default: springs.turns(result);
        }
        return;
    }
    Solvers& self = *static_cast<Solvers*>(instance);
    switch ((Method)(intptr_t)method)
    {
    case ADD: self.add(arguments[0], arguments[1]); break;
    case BEGIN: self.begin(arguments[0], arguments[1]); break;
    case MOVED: self.moved(result); break;
    case MEMORY: self.memory(*static_cast<const int64_t*>(arguments[0]), result); break;
    case MILLISECONDS: self.wait(); *static_cast<double*>(result) = self.spent; break;
    case BIND: self.bind(arguments[0], arguments[1]); break;
    case DRAPED: self.draped(*static_cast<const double*>(arguments[0]), result); break;
    case FINISHED: *static_cast<GDExtensionBool*>(result) = self.left <= 0; break;
    default: break;
    }
}
void call(void* method, GDExtensionClassInstancePtr instance, const GDExtensionConstVariantPtr* arguments, GDExtensionInt count,
    GDExtensionVariantPtr result, GDExtensionCallError* error)
{
    const Method which = (Method)(intptr_t)method;
    const bool takes_reals = which == BEGIN || which == FRAME, takes_two = takes_reals || which == ADD || which == BIND || which == SET_UP;
    const int expected = takes_two ? 2 : which == MEMORY || which == DRAPED ? 1 : 0;
    if (count != expected)
    {
        error->error = count < expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = expected;
        return;
    }
    if (takes_two)
    {
        const GDExtensionTypeFromVariantConstructorFunc convert = takes_reals ? engine.to_reals : engine.to_bytes;
        const GDExtensionPtrDestructor destroy = takes_reals ? engine.reals_free : engine.bytes_free;
        Packed first, second;
        convert(&first, const_cast<GDExtensionVariantPtr>(arguments[0]));
        convert(&second, const_cast<GDExtensionVariantPtr>(arguments[1]));
        const GDExtensionConstTypePtr typed[] = {&first, &second};
        call_typed(method, instance, typed, nullptr);
        destroy(&first);
        destroy(&second);
        return;
    }
    if (which == MILLISECONDS)
    {
        double value = 0;
        call_typed(method, instance, nullptr, &value);
        engine.from_real(result, &value);
        return;
    }
    if (which == FINISHED)
    {
        GDExtensionBool value = false;
        call_typed(method, instance, nullptr, &value);
        engine.from_boolean(result, &value);
        return;
    }
    int64_t index = 0;
    if (which == MEMORY)
        engine.to_integer(&index, const_cast<GDExtensionVariantPtr>(arguments[0]));
    double share = 0;
    if (which == DRAPED)
        engine.to_real(&share, const_cast<GDExtensionVariantPtr>(arguments[0]));
    const GDExtensionConstTypePtr typed[] = {which == DRAPED ? (GDExtensionConstTypePtr)&share : &index};
    Packed value;
    engine.bytes_new(&value, nullptr);
    call_typed(method, instance, typed, &value);
    engine.from_bytes(result, &value);
    engine.bytes_free(&value);
}

GDExtensionObjectPtr create(void*, GDExtensionBool)
{
    static const Name parent("RefCounted"), own("AvbdSolvers");
    GDExtensionObjectPtr object = engine.construct(&parent.data);
    Solvers* self = new Solvers;
    self->owner = object;
    engine.set_instance(object, &own.data, self);
    return object;
}
void destroy(void*, GDExtensionClassInstancePtr instance)
{
    Solvers* self = static_cast<Solvers*>(instance);
    self->wait();
    delete self;
}

GDExtensionObjectPtr create_springs(void*, GDExtensionBool)
{
    static const Name parent("RefCounted"), own("SpringChains");
    GDExtensionObjectPtr object = engine.construct(&parent.data);
    engine.set_instance(object, &own.data, new Springs);
    return object;
}
void destroy_springs(void*, GDExtensionClassInstancePtr instance) { delete static_cast<Springs*>(instance); }

void add_method(const Name& own, const char* name, Method method, std::vector<GDExtensionVariantType> takes, GDExtensionVariantType gives)
{
    static const Name nothing("");
    static const Text no_hint("");
    const Name method_name(name);
    std::vector<std::unique_ptr<Name>> names;
    std::vector<GDExtensionPropertyInfo> arguments;
    std::vector<GDExtensionClassMethodArgumentMetadata> notes(takes.size(), GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE);
    const auto describe = [&](GDExtensionVariantType type, const char* text) {
        names.push_back(std::make_unique<Name>(text));
        // 6: stored and shown, the engine's default usage.
        return GDExtensionPropertyInfo{type, &names.back()->data, const_cast<void**>(&nothing.data), 0, const_cast<void**>(&no_hint.data), 6};
    };
    const char* labels[] = {"first", "second"};
    for (size_t k = 0; k < takes.size(); k++)
        arguments.push_back(describe(takes[k], labels[k]));
    GDExtensionPropertyInfo returns = describe(gives, "");
    GDExtensionClassMethodInfo info{};
    info.name = const_cast<void**>(&method_name.data);
    info.method_userdata = (void*)(intptr_t)method;
    info.call_func = call;
    info.ptrcall_func = call_typed;
    info.method_flags = GDEXTENSION_METHOD_FLAGS_DEFAULT;
    info.has_return_value = gives != GDEXTENSION_VARIANT_TYPE_NIL;
    info.return_value_info = &returns;
    info.argument_count = (uint32_t)takes.size();
    info.arguments_info = arguments.data();
    info.arguments_metadata = notes.data();
    engine.register_method(engine.library, &own.data, &info);
}

void initialize(void*, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE)
        return;
    static const Name own("AvbdSolvers"), springs("SpringChains"), parent("RefCounted"), pool("WorkerThreadPool");
    // The engine has its singletons only now, after its core is up.
    engine.threads = engine.singleton(&pool.data);
    GDExtensionClassCreationInfo4 info{};
    info.is_exposed = true;
    info.create_instance_func = create;
    info.free_instance_func = destroy;
    engine.register_class(engine.library, &own.data, &parent.data, &info);
    const GDExtensionVariantType bytes = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, reals = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
    add_method(own, "add", ADD, {bytes, bytes}, GDEXTENSION_VARIANT_TYPE_NIL);
    add_method(own, "begin", BEGIN, {reals, reals}, GDEXTENSION_VARIANT_TYPE_NIL);
    add_method(own, "moved", MOVED, {}, bytes);
    add_method(own, "memory", MEMORY, {GDEXTENSION_VARIANT_TYPE_INT}, bytes);
    add_method(own, "bind", BIND, {bytes, bytes}, GDEXTENSION_VARIANT_TYPE_NIL);
    add_method(own, "draped", DRAPED, {GDEXTENSION_VARIANT_TYPE_FLOAT}, bytes);
    add_method(own, "finished", FINISHED, {}, GDEXTENSION_VARIANT_TYPE_BOOL);
    add_method(own, "milliseconds", MILLISECONDS, {}, GDEXTENSION_VARIANT_TYPE_FLOAT);
    info.create_instance_func = create_springs;
    info.free_instance_func = destroy_springs;
    engine.register_class(engine.library, &springs.data, &parent.data, &info);
    add_method(springs, "set_up", SET_UP, {bytes, bytes}, GDEXTENSION_VARIANT_TYPE_NIL);
    add_method(springs, "frame", FRAME, {reals, reals}, GDEXTENSION_VARIANT_TYPE_NIL);
    add_method(springs, "turns", TURNS, {}, bytes);
}
void deinitialize(void*, GDExtensionInitializationLevel level)
{
    if (level != GDEXTENSION_INITIALIZATION_SCENE)
        return;
    static const Name own("AvbdSolvers"), springs("SpringChains");
    engine.unregister_class(engine.library, &own.data);
    engine.unregister_class(engine.library, &springs.data);
}
} // namespace

#ifdef _WIN32
__declspec(dllexport)
#else
__attribute__((visibility("default")))
#endif
extern "C" GDExtensionBool avbd_extension_begin(GDExtensionInterfaceGetProcAddress address, GDExtensionClassLibraryPtr library, GDExtensionInitialization* out)
{
#define FIND(field, type, name) engine.field = find<type>(address, name)
    engine.library = library;
    FIND(name_new, GDExtensionInterfaceStringNameNewWithLatin1Chars, "string_name_new_with_latin1_chars");
    FIND(string_new, GDExtensionInterfaceStringNewWithLatin1Chars, "string_new_with_latin1_chars");
    FIND(register_class, GDExtensionInterfaceClassdbRegisterExtensionClass4, "classdb_register_extension_class4");
    FIND(unregister_class, GDExtensionInterfaceClassdbUnregisterExtensionClass, "classdb_unregister_extension_class");
    FIND(register_method, GDExtensionInterfaceClassdbRegisterExtensionClassMethod, "classdb_register_extension_class_method");
    FIND(construct, GDExtensionInterfaceClassdbConstructObject2, "classdb_construct_object2");
    FIND(set_instance, GDExtensionInterfaceObjectSetInstance, "object_set_instance");
    FIND(byte_at, GDExtensionInterfacePackedByteArrayOperatorIndex, "packed_byte_array_operator_index");
    FIND(byte_of, GDExtensionInterfacePackedByteArrayOperatorIndexConst, "packed_byte_array_operator_index_const");
    FIND(real_of, GDExtensionInterfacePackedFloat64ArrayOperatorIndexConst, "packed_float64_array_operator_index_const");
    FIND(add_task, GDExtensionInterfaceWorkerThreadPoolAddNativeGroupTask, "worker_thread_pool_add_native_group_task");
    FIND(call_method, GDExtensionInterfaceObjectMethodBindPtrcall, "object_method_bind_ptrcall");
#undef FIND
    engine.singleton = find<GDExtensionInterfaceGlobalGetSingleton>(address, "global_get_singleton");
    const auto method = find<GDExtensionInterfaceClassdbGetMethodBind>(address, "classdb_get_method_bind");
    const auto built_in = find<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(address, "variant_get_ptr_builtin_method");
    const auto constructor = find<GDExtensionInterfaceVariantGetPtrConstructor>(address, "variant_get_ptr_constructor");
    const auto destructor = find<GDExtensionInterfaceVariantGetPtrDestructor>(address, "variant_get_ptr_destructor");
    const auto from_type = find<GDExtensionInterfaceGetVariantFromTypeConstructor>(address, "get_variant_from_type_constructor");
    const auto to_type = find<GDExtensionInterfaceGetVariantToTypeConstructor>(address, "get_variant_to_type_constructor");
    const GDExtensionVariantType bytes = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, reals = GDEXTENSION_VARIANT_TYPE_PACKED_FLOAT64_ARRAY;
    const Name pool("WorkerThreadPool"), wait("wait_for_group_task_completion"), size("size"), resized("resize");
    // The numbers are the engine's own, from its extension_api.json: they name the signature that is called.
    engine.wait_for_task = method(&pool.data, &wait.data, 1286410249);
    engine.bytes_size = built_in(bytes, &size.data, 3173160232);
    engine.reals_size = built_in(reals, &size.data, 3173160232);
    engine.bytes_resize = built_in(bytes, &resized.data, 848867239);
    engine.bytes_new = constructor(bytes, 0);
    engine.bytes_free = destructor(bytes);
    engine.reals_free = destructor(reals);
    engine.from_bytes = from_type(bytes);
    engine.from_real = from_type(GDEXTENSION_VARIANT_TYPE_FLOAT);
    engine.from_boolean = from_type(GDEXTENSION_VARIANT_TYPE_BOOL);
    engine.to_bytes = to_type(bytes);
    engine.to_reals = to_type(reals);
    engine.to_real = to_type(GDEXTENSION_VARIANT_TYPE_FLOAT);
    engine.to_integer = to_type(GDEXTENSION_VARIANT_TYPE_INT);
    out->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    out->initialize = initialize;
    out->deinitialize = deinitialize;
    return engine.name_new && engine.register_class && engine.singleton && engine.wait_for_task && engine.add_task;
}
