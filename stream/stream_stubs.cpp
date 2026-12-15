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
  std::shared_ptr<Screen> screen;
  std::shared_ptr<Session> session;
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
  return handle_of(new Player{std::make_shared<Screen>(Int_val(fd)), nullptr});
}

value telly_player_start(value handle, value feed, value sound) {
  Player* player = of<Player>(handle);
  if (player->session != nullptr) player->session->Stop();
  player->session = std::make_shared<Session>(
      player->screen, *of<std::shared_ptr<Feed>>(feed),
      Is_some(sound) ? *of<std::shared_ptr<Feed>>(Some_val(sound)) : nullptr);
  player->session->Start();
  return Val_unit;
}

value telly_player_stop(value handle) {
  Player* player = of<Player>(handle);
  if (player->session != nullptr) player->session->Stop();
  player->session = nullptr;
  return Val_unit;
}

value telly_player_volume(value handle, value volume) {
  of<Player>(handle)->screen->volume = Double_val(volume);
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
