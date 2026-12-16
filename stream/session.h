// What is watched: pictures and sound decoded by the Media Kit, each on a
// thread of its own, the pictures shown in time with the sound.

#pragma once

#include <MediaFile.h>
#include <MediaTrack.h>
#include <OS.h>
#include <SoundPlayer.h>
#include <string.h>
#include <unistd.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "feed.h"

struct Picture {
  int32 width = 0, height = 0;
  std::vector<char> pixels;  // B_RGB32, rows without gaps
};

enum State { kIdle, kOpening, kPlaying, kEnded, kFailed };

// What the sound of a session is taken from.
class Hearer {
 public:
  virtual void Fill(float* out, size_t frames) = 0;

 protected:
  ~Hearer() = default;
};

// What every session of a program shares, and outlives them.
struct Screen {
  explicit Screen(int fd) : fd(fd) {}
  ~Screen() {
    if (player_ != nullptr) player_->Stop();
  }

  const int fd;  // a byte is written to it when something happens
  std::atomic<float> volume{1};

  void Wake() const {
    char byte = 0;
    if (write(fd, &byte, 1) < 0) {
      // A full pipe already wakes whoever waits.
    }
  }

  // Plays the hearer's sound, of this rate, in place of any other's. The
  // player is the program's one, kept from session to session: a player
  // deleted as another is made lets the Media Kit's thread outlive it.
  bool Hear(Hearer* hearer, int rate, bigtime_t* latency) {
    std::lock_guard<std::mutex> making(making_);
    if (player_ == nullptr || rate_ != rate) {
      if (player_ != nullptr) player_->Stop();
      player_.reset();
      rate_ = 0;
      media_raw_audio_format format = media_raw_audio_format::wildcard;
      format.frame_rate = rate;
      format.channel_count = 2;
      format.format = media_raw_audio_format::B_AUDIO_FLOAT;
      format.byte_order = B_MEDIA_HOST_ENDIAN;
      format.buffer_size = 2048 * 2 * sizeof(float);
      auto player = std::make_unique<BSoundPlayer>(&format, "Telly", &Screen::Filled, nullptr, this);
      if (player->InitCheck() != B_OK || player->Start() != B_OK) return false;
      player->SetHasData(true);
      player_ = std::move(player);
      rate_ = rate;
    }
    *latency = player_->Latency();
    std::lock_guard<std::mutex> guard(hearing_);
    hearer_ = hearer;
    return true;
  }

  // Once it returns, the hearer is not asked for sound again.
  void Unhear(Hearer* hearer) {
    std::lock_guard<std::mutex> guard(hearing_);
    if (hearer_ == hearer) hearer_ = nullptr;
  }

 private:
  static void Filled(void* cookie, void* buffer, size_t size, const media_raw_audio_format&) {
    Screen* screen = static_cast<Screen*>(cookie);
    float* out = static_cast<float*>(buffer);
    size_t frames = size / sizeof(float) / 2;
    std::lock_guard<std::mutex> guard(screen->hearing_);
    if (screen->hearer_ != nullptr)
      screen->hearer_->Fill(out, frames);
    else
      std::fill(out, out + frames * 2, 0.0f);
  }

  std::mutex making_, hearing_;
  // Deleted before the locks its thread takes.
  std::unique_ptr<BSoundPlayer> player_;
  int rate_ = 0;
  Hearer* hearer_ = nullptr;
};

// One broadcast, decoded from when it is made until it is deleted, which waits
// for its thread: all a thread waits for, Stop wakes.
class Session final : public Hearer {
 public:
  Session(Screen* screen, std::shared_ptr<Feed> feed, std::shared_ptr<Feed> sound)
      : screen_(screen), feed_(std::move(feed)), sound_(std::move(sound)) {
    thread_ = std::thread([this] {
      Run();
      done_ = true;
    });
  }
  ~Session() {
    Stop();
    thread_.join();
  }

  // Whether deleting it waits for nothing.
  bool Done() const { return done_; }

  void Stop() {
    feed_->Stop();
    if (sound_ != nullptr) sound_->Stop();
    std::lock_guard<std::mutex> guard(lock_);
    stopped_ = true;
    changed_.notify_all();
  }

  State Now(std::string* why) {
    std::lock_guard<std::mutex> guard(lock_);
    *why = why_;
    return state_;
  }

  // The picture to show, once.
  bool Take(Picture* picture) {
    std::lock_guard<std::mutex> guard(lock_);
    if (!fresh_) return false;
    fresh_ = false;
    std::swap(*picture, shown_);
    return true;
  }

 private:
  static constexpr bigtime_t kLate = 80000;
  static constexpr bigtime_t kAstray = 8000000;  // a clock that jumped
  static constexpr int kRing = 3;                // in seconds
  static constexpr float kLead = 0.4;            // before sound begins
  static constexpr size_t kLargest = 1920 * 1088 * 4;
  static constexpr int kTolerated = 100;         // bad frames on end

  void Say(State state, const std::string& why = {}) {
    {
      std::lock_guard<std::mutex> guard(lock_);
      if (stopped_) return;
      state_ = state;
      why_ = why;
    }
    screen_->Wake();
  }

  bool Stopped() {
    std::lock_guard<std::mutex> guard(lock_);
    return stopped_;
  }

  static BMediaTrack* Track(BMediaFile& file, media_format* format, media_type type) {
    for (int32 i = 0; i < file.CountTracks(); i++) {
      BMediaTrack* track = file.TrackAt(i);
      if (track == nullptr) continue;
      media_format encoded;
      encoded.Clear();
      bool wanted = track->InitCheck() == B_OK && track->EncodedFormat(&encoded) == B_OK;
      if (type == B_MEDIA_RAW_VIDEO)
        wanted = wanted && encoded.IsVideo();
      else
        wanted = wanted && encoded.IsAudio();
      if (wanted) {
        format->Clear();
        format->type = type;
        if (type == B_MEDIA_RAW_VIDEO) {
          format->u.raw_video = media_raw_video_format::wildcard;
          format->u.raw_video.display.format = B_RGB32;
        } else {
          format->u.raw_audio = media_raw_audio_format::wildcard;
          format->u.raw_audio.format = media_raw_audio_format::B_AUDIO_FLOAT;
        }
        if (track->DecodedFormat(format) == B_OK && format->type == type) return track;
      }
      // Not released, as it is the file's one of that number, maybe in use.
    }
    return nullptr;
  }

  void Run() {
    Say(kOpening);
    Feed_io io(feed_);
    BMediaFile file(&io);
    std::unique_ptr<Feed_io> sound_io;
    std::unique_ptr<BMediaFile> sound_file;
    if (sound_ != nullptr) {
      sound_io = std::make_unique<Feed_io>(sound_);
      sound_file = std::make_unique<BMediaFile>(sound_io.get());
    }
    BMediaTrack* video = nullptr;
    BMediaTrack* audio = nullptr;
    media_format pictures, sounds;
    if (file.InitCheck() == B_OK) {
      video = Track(file, &pictures, B_MEDIA_RAW_VIDEO);
      if (sound_file == nullptr) audio = Track(file, &sounds, B_MEDIA_RAW_AUDIO);
    }
    if (sound_file != nullptr && sound_file->InitCheck() == B_OK)
      audio = Track(*sound_file, &sounds, B_MEDIA_RAW_AUDIO);
    if (video == nullptr && audio == nullptr) {
      Say(kFailed, "It sends nothing this computer can play.");
      return;
    }
    int64 seen = feed_->FirstTime(true);
    int64 heard = (sound_ != nullptr ? sound_ : feed_)->FirstTime(false);
    if (seen >= 0 && heard >= 0) {
      bigtime_t apart = (heard - seen) * 100 / 9;
      if (apart > -kAstray && apart < kAstray) apart_ = apart;
    }
    sounds_ = audio != nullptr && Listen(sounds.u.raw_audio);
    Say(kPlaying);
    std::thread listening;
    if (sounds_) listening = std::thread([&] { Hear(audio, sounds.u.raw_audio); });
    if (video != nullptr) See(video, pictures.u.raw_video);
    if (listening.joinable()) listening.join();
    if (sounds_) screen_->Unhear(this);
    Say(kEnded);
  }

  // The pictures.
  void See(BMediaTrack* track, const media_raw_video_format& format) {
    size_t width = format.display.line_width, height = format.display.line_count;
    size_t row = std::max((size_t)format.display.bytes_per_row, width * 4);
    // Room for a broadcast that grows to what its advertisements are.
    std::vector<char> frame(std::max(row * height, kLargest));
    bigtime_t period = format.field_rate > 0 ? 1000000 / format.field_rate : 40000;
    bigtime_t last = -period, skew = 0;
    int bad = 0, dropped = 0;
    for (;;) {
      int64 count = 0;
      media_header header = {};
      status_t status = track->ReadFrames(frame.data(), &count, &header);
      if (Stopped() || status == B_LAST_BUFFER_ERROR) return;
      if (status != B_OK) {
        if (++bad > kTolerated) return;
        snooze(5000);
        continue;
      }
      bad = 0;
      bigtime_t when = header.start_time >= 0 ? header.start_time : last + period;
      last = when;
      bigtime_t late = Wait(when, &skew);
      if (Stopped()) return;
      // Of those that are late, one in a while, so that something moves.
      if (late > kLate && ++dropped % 8 != 0) continue;
      const media_video_header& now = header.u.raw_video;
      if (now.display_line_width > 0 && now.display_line_count > 0 &&
          now.bytes_per_row >= now.display_line_width * 4 &&
          (size_t)now.bytes_per_row * now.display_line_count <= frame.size()) {
        width = now.display_line_width;
        height = now.display_line_count;
        row = now.bytes_per_row;
      }
      Show(frame, width, height, row);
    }
  }

  // Until it is time for the picture of [when], or how late it is.
  bigtime_t Wait(bigtime_t when, bigtime_t* skew) {
    std::unique_lock<std::mutex> held(lock_);
    for (;;) {
      if (stopped_) return 0;
      if (!first_) return 0;
      bigtime_t clock;
      if (!sounds_) {
        if (!begun_) {
          begun_ = true;
          base_ = when;
          based_ = system_time();
        }
        clock = base_ + system_time() - based_;
      } else if (!begun_) {
        changed_.wait_for(held, std::chrono::milliseconds(20));
        continue;
      } else {
        clock = running_ ? base_ + (system_time() - based_) : base_;
      }
      bigtime_t ahead = when + *skew - clock;
      if (ahead > kAstray || ahead < -kAstray) {
        *skew = clock - when;
        ahead = 0;
      }
      if (ahead <= 1000) return -ahead;
      changed_.wait_for(held, std::chrono::microseconds(std::min(ahead, (bigtime_t)20000)));
    }
  }

  void Show(const std::vector<char>& frame, size_t width, size_t height, size_t row) {
    {
      std::lock_guard<std::mutex> guard(lock_);
      if (stopped_) return;
      shown_.width = width;
      shown_.height = height;
      shown_.pixels.resize(width * height * 4);
      for (size_t y = 0; y < height; y++)
        memcpy(&shown_.pixels[y * width * 4], &frame[y * row], width * 4);
      fresh_ = true;
      first_ = true;
    }
    screen_->Wake();
  }

  // The sound.
  bool Listen(const media_raw_audio_format& wanted) {
    if (wanted.frame_rate <= 0 || wanted.channel_count == 0 || wanted.buffer_size == 0) return false;
    rate_ = (int)wanted.frame_rate;
    ring_.assign((size_t)rate_ * kRing * 2, 0);
    return screen_->Hear(this, rate_, &latency_);
  }

  void Hear(BMediaTrack* track, const media_raw_audio_format& format) {
    size_t channels = format.channel_count;
    std::vector<float> buffer(format.buffer_size / sizeof(float) + 4096 * channels);
    bigtime_t next = 0;
    int bad = 0;
    for (;;) {
      int64 frames = 0;
      media_header header = {};
      status_t status = track->ReadFrames(buffer.data(), &frames, &header);
      std::unique_lock<std::mutex> held(lock_);
      if (stopped_) return;
      if (status == B_LAST_BUFFER_ERROR || (status != B_OK && ++bad > kTolerated)) {
        heard_all_ = true;
        return;
      }
      if (status != B_OK) {
        changed_.wait_for(held, std::chrono::milliseconds(5));
        continue;
      }
      bad = 0;
      if (header.start_time >= 0) next = header.start_time;
      size_t room = ring_.size() / 2;
      changed_.wait(held, [&] { return stopped_ || count_ + frames <= room; });
      if (stopped_) return;
      for (int64 i = 0; i < frames; i++) {
        const float* from = &buffer[i * channels];
        float left = from[0], right = channels > 1 ? from[1] : from[0];
        if (channels >= 5) {
          // Front, center, (low,) and surround, as they come from a film.
          size_t side = channels >= 6 ? 4 : 3;
          left = (left + 0.7f * from[2] + 0.5f * from[side]) * 0.6f;
          right = (right + 0.7f * from[2] + 0.5f * from[side + 1]) * 0.6f;
        }
        size_t at = (start_ + count_) % room * 2;
        ring_[at] = left;
        ring_[at + 1] = right;
        count_++;
      }
      next += frames * 1000000 / rate_;
      upto_ = next + apart_;
    }
  }

  void Fill(float* out, size_t frames) override {
    std::unique_lock<std::mutex> held(lock_);
    bigtime_t heard = system_time() + latency_;
    size_t given = 0, room = ring_.size() / 2;
    float volume = screen_->volume;
    if (stopped_) {
      waiting_ = true;
    } else if (waiting_ && (count_ >= rate_ * kLead || heard_all_)) {
      waiting_ = false;
    }
    if (!waiting_) given = std::min(frames, count_);
    if (given > 0) {
      base_ = upto_ - (bigtime_t)count_ * 1000000 / rate_;
      based_ = heard;
      begun_ = running_ = true;
    }
    for (size_t i = 0; i < given; i++) {
      size_t at = (start_ + i) % room * 2;
      out[i * 2] = ring_[at] * volume;
      out[i * 2 + 1] = ring_[at + 1] * volume;
    }
    start_ = (start_ + given) % room;
    count_ -= given;
    if (given < frames && !waiting_) {
      if (heard_all_) {
        // The pictures that are left go by themselves.
      } else {
        waiting_ = true;
        if (running_) base_ += system_time() - based_;
        running_ = false;
      }
    }
    changed_.notify_all();
    held.unlock();
    std::fill(out + given * 2, out + frames * 2, 0.0f);
  }

  Screen* const screen_;
  const std::shared_ptr<Feed> feed_, sound_;
  std::mutex lock_;
  std::condition_variable changed_;
  // Under the lock.
  bool stopped_ = false;
  State state_ = kOpening;
  std::string why_;
  Picture shown_;
  bool fresh_ = false, first_ = false;
  std::vector<float> ring_;  // stereo
  size_t start_ = 0, count_ = 0;
  bool waiting_ = true, heard_all_ = false;
  bigtime_t upto_ = 0;  // when what the ring holds ends
  // At [based_], the picture of [base_] is due.
  bool begun_ = false, running_ = false;
  bigtime_t base_ = 0, based_ = 0;
  // Set before the threads that read them.
  int rate_ = 0;
  bool sounds_ = false;
  bigtime_t apart_ = 0;  // how much later the first sound is than the first picture
  bigtime_t latency_ = 0;
  std::atomic<bool> done_{false};
  std::thread thread_;
};
