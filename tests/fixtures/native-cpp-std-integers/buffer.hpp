#pragma once

#include <cstddef>
#include <cstdint>

namespace bytes {

class Buffer {
public:
  explicit Buffer(std::size_t size) : size_(size) {}
  Buffer(const Buffer &other) : size_(other.size_) {}
  Buffer &operator=(const Buffer &other) { size_ = other.size_; return *this; }
  Buffer(Buffer &&) = delete;
  Buffer &operator=(Buffer &&) = delete;
  ~Buffer() {}

  std::size_t size() const { return size_; }
  std::int16_t shifted(std::int8_t by) const { return static_cast<std::int16_t>(size_ + by); }
  void grow(const std::uint32_t by) { size_ += by; }
  static std::uint8_t low(std::uint64_t value) { return static_cast<std::uint8_t>(value); }

private:
  std::size_t size_;
};

inline std::size_t twice(std::size_t size) { return size * 2; }

}  // namespace bytes
