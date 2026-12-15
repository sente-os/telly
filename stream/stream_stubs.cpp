#include <list>
#include <memory>
#include <string>

#include "session.h"

extern "C" {
#include <caml/alloc.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/threads.h>
}

namespace {

struct Player {
  // In this order, as each needs those before it to its end.
  std::unique_ptr<Screen> screen;  // none once it is closed
  std::list<std::unique_ptr<Session>> ending;
  std::unique_ptr<Session> session;

  // Told to stop, and kept until it has, so that the next need not wait.
  void Stop() {
    if (session != nullptr) {
      session->Stop();
      ending.push_back(std::move(session));
    }
    ending.remove_if([](const std::unique_ptr<Session>& session) { return session->Done(); });
  }
};

template <typename T>
T* of(value handle) {
  return reinterpret_cast<T*>(Nativeint_val(handle));
}

value handle_of(void* pointer) { return caml_copy_nativeint(reinterpret_cast<intnat>(pointer)); }

std::string text_of(value text) { return std::string(String_val(text), caml_string_length(text)); }

value text(const std::string& text) {
  return caml_alloc_initialized_string(text.size(), text.data());
}

}  // namespace

extern "C" {

value telly_player_create(value fd) {
  return handle_of(new Player{std::make_unique<Screen>(Int_val(fd)), {}, nullptr});
}

value telly_player_start(value handle, value feed, value sound) {
  Player* player = of<Player>(handle);
  std::shared_ptr<Feed> pictures = *of<std::shared_ptr<Feed>>(feed);
  std::shared_ptr<Feed> sounds =
      Is_some(sound) ? *of<std::shared_ptr<Feed>>(Some_val(sound)) : nullptr;
  player->Stop();
  if (player->screen == nullptr) {
    pictures->Stop();
    if (sounds != nullptr) sounds->Stop();
    return Val_unit;
  }
  player->session = std::make_unique<Session>(player->screen.get(), pictures, sounds);
  return Val_unit;
}

value telly_player_stop(value handle) {
  of<Player>(handle)->Stop();
  return Val_unit;
}

// Stops it for good: no thread of it is left once it returns.
value telly_player_close(value handle) {
  CAMLparam1(handle);
  Player* player = of<Player>(handle);
  player->Stop();
  caml_release_runtime_system();
  player->ending.clear();
  player->screen.reset();
  caml_acquire_runtime_system();
  CAMLreturn(Val_unit);
}

value telly_player_volume(value handle, value volume) {
  Player* player = of<Player>(handle);
  if (player->screen != nullptr) player->screen->volume = Double_val(volume);
  return Val_unit;
}

value telly_player_state(value handle) {
  CAMLparam1(handle);
  CAMLlocal2(pair, said);
  Player* player = of<Player>(handle);
  std::string why;
  State state = player->session != nullptr ? player->session->Now(&why) : kIdle;
  said = text(why);
  pair = caml_alloc_small(2, 0);
  Field(pair, 0) = Val_int(state);
  Field(pair, 1) = said;
  CAMLreturn(pair);
}

value telly_player_take(value handle) {
  CAMLparam1(handle);
  CAMLlocal3(pixels, picture, some);
  Player* player = of<Player>(handle);
  Picture taken;
  if (player->session == nullptr || !player->session->Take(&taken)) CAMLreturn(Val_none);
  pixels = caml_alloc_initialized_string(taken.pixels.size(), taken.pixels.data());
  picture = caml_alloc_small(3, 0);
  Field(picture, 0) = Val_int(taken.width);
  Field(picture, 1) = Val_int(taken.height);
  Field(picture, 2) = pixels;
  some = caml_alloc_some(picture);
  CAMLreturn(some);
}

value telly_feed_create(value) { return handle_of(new std::shared_ptr<Feed>(new Feed)); }

value telly_feed_append(value feed, value data) {
  CAMLparam2(feed, data);
  std::shared_ptr<Feed> into = *of<std::shared_ptr<Feed>>(feed);
  std::string more = text_of(data);
  caml_release_runtime_system();
  bool wanted = into->Append(more.data(), more.size());
  caml_acquire_runtime_system();
  CAMLreturn(Val_bool(wanted));
}

value telly_feed_finish(value feed) {
  (*of<std::shared_ptr<Feed>>(feed))->Finish();
  return Val_unit;
}

value telly_feed_stop(value feed) {
  (*of<std::shared_ptr<Feed>>(feed))->Stop();
  return Val_unit;
}

value telly_feed_drop(value feed) {
  delete of<std::shared_ptr<Feed>>(feed);
  return Val_unit;
}

}  // extern "C"
