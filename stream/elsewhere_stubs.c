// The Media Kit is Haiku's. Elsewhere the program links, so that it builds and
// its tests run, and a call says so.

#include <caml/fail.h>
#include <caml/mlvalues.h>

#define NOT_HERE(name) \
  value name(value unused) { caml_failwith(#name ": only on Haiku"); }

NOT_HERE(telly_player_create)
NOT_HERE(telly_player_start)
NOT_HERE(telly_player_stop)
NOT_HERE(telly_player_close)
NOT_HERE(telly_player_volume)
NOT_HERE(telly_player_state)
NOT_HERE(telly_player_take)
NOT_HERE(telly_feed_create)
NOT_HERE(telly_feed_append)
NOT_HERE(telly_feed_finish)
NOT_HERE(telly_feed_stop)
NOT_HERE(telly_feed_drop)
