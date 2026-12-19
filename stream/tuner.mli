(** Follows a broadcast, wherever its server has it next. *)

type error = [ Line.error | Channels.Hls.error | `Broadcast of string ]

val error_to_string : error -> string

val watch :
  Player.t ->
  web:Guitype_web.t ->
  now:(unit -> Ptime.t) ->
  mono_clock:_ Eio.Time.Mono.t ->
  Channels.Playlist.channel ->
  (unit, error) result
(** Until it ends, or the fiber is cancelled: the player is the caller's to
    stop. *)

(** {1 Without a network or a player} *)

type 'feed outside = {
  look : string -> (Line.found, error) result;  (** {!Line.look}. *)
  get : string -> (Line.document, error) result;  (** {!Line.get}. *)
  fetch :
    'feed ->
    ?part:Channels.Hls.bytes ->
    ?cipher:string * string ->
    string ->
    (unit, error) result;
      (** {!Line.fetch}. *)
  with_feed : 'a. ('feed -> 'a) -> 'a;  (** {!Feed.with_}. *)
  finish : 'feed -> unit;  (** {!Feed.finish}. *)
  start : ?sound:'feed -> 'feed -> unit;  (** {!Player.start}. *)
  await_over : unit -> Player.state;  (** {!Player.await_over}. *)
}
(** What it follows a broadcast with. *)

val watch_with :
  mono_clock:_ Eio.Time.Mono.t -> string -> _ outside -> (unit, error) result
(** {!watch}, of what is at an address. *)
