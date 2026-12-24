#pragma once

#include <stddef.h>
#include <cstdint>
#include <stdint.h>

// Each function returns its own number, so the output says which one ran.
namespace widths {

inline int longs(long) { return 1; }
inline int longs(unsigned long) { return 2; }

inline int narrow(std::int8_t) { return 3; }
inline int narrow(double) { return 4; }

inline int shorts(std::int16_t) { return 5; }
inline int shorts(std::uint16_t) { return 6; }

inline int size(size_t) { return 7; }
inline int size(int) { return 8; }

// Z cannot call the second one, but C++ still weighs it.
inline int hidden(long) { return 9; }
inline int hidden(char) { return 10; }

// Not part of an overload set Z sees; C++ prefers it unless the type is exact.
inline int plain(long) { return 11; }
template <typename T> int plain(T) { return 12; }

class Counter {
public:
  explicit Counter(long) : value_(20) {}
  explicit Counter(unsigned long) : value_(21) {}
  Counter(const Counter &other) : value_(other.value_) {}
  Counter &operator=(const Counter &other) { value_ = other.value_; return *this; }
  Counter(Counter &&) = delete;
  Counter &operator=(Counter &&) = delete;
  ~Counter() {}
  int value() const { return value_; }
  int add(int8_t) const { return 22; }
  int add(double) const { return 23; }
  static int from(uint32_t) { return 24; }
  static int from(long) { return 25; }

private:
  int value_;
};

}  // namespace widths

inline int global_width(long) { return 30; }
inline int global_width(unsigned long) { return 31; }
