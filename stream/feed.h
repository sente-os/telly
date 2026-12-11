// A broadcast as it comes: bytes put in at one end by whoever fetches them,
// and read at the other by the Media Kit, as a file without an end.

#pragma once

#include <MediaIO.h>
#include <string.h>

#include <algorithm>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <vector>

class Feed {
 public:
  // False once nothing more is wanted.
  bool Append(const char* data, size_t size) {
    std::unique_lock<std::mutex> held(lock_);
    changed_.wait(held, [this] { return stopped_ || End() - furthest_ < kAhead; });
    if (stopped_) return false;
    data_.insert(data_.end(), data, data + size);
    changed_.notify_all();
    return true;
  }

  // There is no more.
  void Finish() {
    std::lock_guard<std::mutex> guard(lock_);
    over_ = true;
    changed_.notify_all();
  }

  // Nobody waits any longer.
  void Stop() {
    std::lock_guard<std::mutex> guard(lock_);
    stopped_ = over_ = true;
    changed_.notify_all();
  }

  ssize_t ReadAt(int64 place, void* buffer, size_t size) {
    std::unique_lock<std::mutex> held(lock_);
    changed_.wait(held, [&] { return over_ || place < End(); });
    if (stopped_ || place >= End()) return 0;
    if (place < first_) return B_BAD_VALUE;
    size = std::min(size, (size_t)(End() - place));
    memcpy(buffer, &data_[place - first_], size);
    if (place + (int64)size > furthest_) {
      furthest_ = place + size;
      int64 done = furthest_ - kBehind - first_;
      if (done > kBehind) {
        data_.erase(data_.begin(), data_.begin() + done);
        first_ += done;
      }
      changed_.notify_all();
    }
    return size;
  }

  // When the first picture or sound is, as an MPEG transport stream has it, in
  // ninety thousandths of a second: what the Media Kit does not say. -1 where
  // it is not such a stream.
  int64 FirstTime(bool picture) {
    std::lock_guard<std::mutex> guard(lock_);
    if (first_ != 0) return -1;
    const uint8* data = reinterpret_cast<const uint8*>(data_.data());
    for (size_t at = 0; at + kPacket <= data_.size() && data[at] == 0x47; at += kPacket) {
      if (!(data[at + 1] & 0x40) || !(data[at + 3] & 0x10)) continue;
      size_t from = at + 4;
      if (data[at + 3] & 0x20) from += 1 + data[at + 4];
      if (from + 14 > at + kPacket) continue;
      const uint8* pes = data + from;
      if (pes[0] != 0 || pes[1] != 0 || pes[2] != 1 || !(pes[7] & 0x80)) continue;
      bool shows = (pes[3] & 0xf0) == 0xe0;
      bool sounds = (pes[3] & 0xe0) == 0xc0 || pes[3] == 0xbd;
      if (picture ? !shows : !sounds) continue;
      return ((int64)(pes[9] >> 1 & 7) << 30) | ((int64)pes[10] << 22) |
             ((int64)(pes[11] >> 1) << 15) | ((int64)pes[12] << 7) | (pes[13] >> 1);
    }
    return -1;
  }

 private:
  static constexpr size_t kPacket = 188;
  static constexpr int64 kAhead = 48 * 1024 * 1024;
  // The Media Kit reads each track's packets in their own time.
  static constexpr int64 kBehind = 16 * 1024 * 1024;

  int64 End() const { return first_ + (int64)data_.size(); }

  std::mutex lock_;
  std::condition_variable changed_;
  std::vector<char> data_;  // from [first_] on
  int64 first_ = 0, furthest_ = 0;
  bool over_ = false, stopped_ = false;
};

class Feed_io : public BMediaIO {
 public:
  explicit Feed_io(std::shared_ptr<Feed> feed) : feed_(std::move(feed)) {}

  void GetFlags(int32* flags) const override {
    *flags = B_MEDIA_STREAMING | B_MEDIA_SEEK_BACKWARD;
  }
  ssize_t ReadAt(off_t place, void* buffer, size_t size) override {
    return feed_->ReadAt(place, buffer, size);
  }
  ssize_t Read(void* buffer, size_t size) override {
    ssize_t read = ReadAt(place_, buffer, size);
    if (read > 0) place_ += read;
    return read;
  }
  ssize_t WriteAt(off_t, const void*, size_t) override { return B_NOT_ALLOWED; }
  off_t Seek(off_t place, uint32 from) override {
    if (from == SEEK_END) return B_NOT_SUPPORTED;
    return place_ = from == SEEK_SET ? place : place_ + place;
  }
  off_t Position() const override { return place_; }
  status_t SetSize(off_t) override { return B_NOT_SUPPORTED; }
  status_t GetSize(off_t*) const override { return B_NOT_SUPPORTED; }

 private:
  std::shared_ptr<Feed> feed_;
  off_t place_ = 0;
};
