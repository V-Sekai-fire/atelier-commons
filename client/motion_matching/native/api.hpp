// SPDX-License-Identifier: MIT
// Copyright (c) 2026 K. S. Ernest (iFire) Lee
// What guest/mm/main.cpp of interactor-motion-matching-guest takes from the sandbox's own api.hpp, so that the same
// file compiles into an engine extension. Every function the guest registers becomes a Call: how it is called with the
// engine's values, and the types the engine is told of.
#pragma once
#include <cstdint>
#include <string>
#include <utility>
#include <vector>

struct Value
{
    enum Kind { NOTHING, INTEGER, REAL, TEXT, BYTES, INTEGERS, REALS, WIDE_REALS } kind = NOTHING;
    int64_t integer = 0;
    double real = 0;
    std::string text;
    std::vector<uint8_t> bytes;
    std::vector<int32_t> integers;
    std::vector<float> reals;
    std::vector<double> wide_reals;
};

struct String
{
    std::string text;
    explicit String(std::string from) : text(std::move(from)) {}
    std::string utf8() const { return text; }
};
template <class Element> struct PackedArray
{
    std::vector<Element> elements;
    explicit PackedArray(std::vector<Element> from) : elements(std::move(from)) {}
    std::vector<Element> fetch() const { return elements; }
};
struct Variant
{
    Value value;
    explicit Variant(String from) { value.kind = Value::TEXT, value.text = std::move(from.text); }
    explicit Variant(PackedArray<float> from) { value.kind = Value::REALS, value.reals = std::move(from.elements); }
    explicit Variant(PackedArray<double> from) { value.kind = Value::WIDE_REALS, value.wide_reals = std::move(from.elements); }
};

template <class Type> struct Taken;
template <> struct Taken<double>
{
    static constexpr Value::Kind kind = Value::REAL;
    static double from(Value& value) { return value.real; }
};
template <> struct Taken<int64_t>
{
    static constexpr Value::Kind kind = Value::INTEGER;
    static int64_t from(Value& value) { return value.integer; }
};
template <> struct Taken<int>
{
    static constexpr Value::Kind kind = Value::INTEGER;
    static int from(Value& value) { return (int)value.integer; }
};
template <> struct Taken<String>
{
    static constexpr Value::Kind kind = Value::TEXT;
    static String from(Value& value) { return String(std::move(value.text)); }
};
template <> struct Taken<PackedArray<uint8_t>>
{
    static constexpr Value::Kind kind = Value::BYTES;
    static PackedArray<uint8_t> from(Value& value) { return PackedArray<uint8_t>(std::move(value.bytes)); }
};
template <> struct Taken<PackedArray<int32_t>>
{
    static constexpr Value::Kind kind = Value::INTEGERS;
    static PackedArray<int32_t> from(Value& value) { return PackedArray<int32_t>(std::move(value.integers)); }
};
template <> struct Taken<PackedArray<float>>
{
    static constexpr Value::Kind kind = Value::REALS;
    static PackedArray<float> from(Value& value) { return PackedArray<float>(std::move(value.reals)); }
};

template <> struct Taken<PackedArray<double>>
{
    static constexpr Value::Kind kind = Value::WIDE_REALS;
    static PackedArray<double> from(Value& value) { return PackedArray<double>(std::move(value.wide_reals)); }
};

struct Call
{
    const char* name;
    std::vector<Value::Kind> takes;
    Value::Kind gives;
    Value (*run)(std::vector<Value>& arguments);
};
inline std::vector<Call> calls;

template <class Function, Function function> struct Registered;
template <class... Types, Variant (*function)(Types...)> struct Registered<Variant (*)(Types...), function>
{
    template <size_t... Index> static Value call(std::vector<Value>& arguments, std::index_sequence<Index...>)
    {
        return function(Taken<Types>::from(arguments[Index])...).value;
    }
    static Value run(std::vector<Value>& arguments) { return call(arguments, std::index_sequence_for<Types...>{}); }
    static void add(const char* name, const char* gives)
    {
        calls.push_back({name, {Taken<Types>::kind...}, std::string(gives) == "String" ? Value::TEXT : std::string(gives) == "PackedFloat64Array" ? Value::WIDE_REALS : Value::REALS, run});
    }
};
#define ADD_API_FUNCTION(function, gives, takes, says) Registered<decltype(&function), &function>::add(#function, gives)
inline void halt() {}
