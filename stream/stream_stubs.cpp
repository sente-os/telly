#include <memory>
#include <string>

#include "line.h"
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

value telly_line_create(value agent, value referrer) {
  return handle_of(new Line(text_of(agent), text_of(referrer)));
}

value telly_line_begin(value line) {
  of<Line>(line)->Begin();
  return Val_unit;
}

value telly_line_stop(value line) {
  of<Line>(line)->Stop();
  return Val_unit;
}

value telly_line_drop(value line) {
  delete of<Line>(line);
  return Val_unit;
}

// Why not, or ""; what there is, where it was, and whether it was left at its
// start.
value telly_line_get(value handle, value address, value playlist) {
  CAMLparam3(handle, address, playlist);
  CAMLlocal4(found, why_, body_, at_);
  Line* line = of<Line>(handle);
  std::string url = text_of(address), body, at;
  bool wanted = Bool_val(playlist), endless = false;
  caml_release_runtime_system();
  std::string why = line->Get(url, wanted, &body, &at, &endless);
  caml_acquire_runtime_system();
  why_ = text(why);
  body_ = text(body);
  at_ = text(at);
  found = caml_alloc_small(4, 0);
  Field(found, 0) = why_;
  Field(found, 1) = body_;
  Field(found, 2) = at_;
  Field(found, 3) = Val_bool(endless);
  CAMLreturn(found);
}

value telly_line_fetch(value handle, value feed, value address, value range, value cipher) {
  CAMLparam5(handle, feed, address, range, cipher);
  Line* line = of<Line>(handle);
  std::shared_ptr<Feed> into = *of<std::shared_ptr<Feed>>(feed);
  std::string url = text_of(address), part = text_of(range);
  std::string key = text_of(Field(cipher, 0)), vector = text_of(Field(cipher, 1));
  caml_release_runtime_system();
  std::string why = line->Fetch(into.get(), url, part, key, vector);
  caml_acquire_runtime_system();
  CAMLreturn(text(why));
}

}  // extern "C"
