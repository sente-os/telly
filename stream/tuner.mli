(** Follows a broadcast, wherever its server has it next. *)

type error = [ Line.error | Channels.Hls.error | `Broadcast of string ]

val error_to_string : error -> string

val watch :
  Player.t ->
  web:Guitype_web.t ->
  now:(unit -> Ptime.t) ->
  mono_clock:_ Eio.Time.Mono.t ->
  Channels.Playlist.channel ->
  (unit, [> error ]) result
(** Until it ends, or the fiber is cancelled: the player is the caller's to
    stop. *)
