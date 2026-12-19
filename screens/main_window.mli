(** Telly's windows: the channels and what is watched, the Guide, the playlists
    and the whole screen. *)

type player = {
  watch : Channels.Playlist.channel -> (unit, Stream.Tuner.error) result;
      (** Plays the channel until it ends, or the fiber is cancelled. *)
  stop : unit -> unit;
  set_volume : float -> unit;  (** From 0 to 1. *)
  await : unit -> Stream.Player.event;
      (** Waits for the next picture or state, as {!Stream.Player.await}. *)
}
(** What plays a channel, one at a time. *)

val make :
  player:player ->
  download:Store.download ->
  now:(unit -> Ptime.t) ->
  zone:(unit -> Ptime.tz_offset_s) ->
  mono_clock:_ Eio.Time.Mono.t ->
  domains:_ Eio.Domain_manager.t ->
  settings:string ->
  cache:string ->
  unit ->
  unit
(** Opens the window, and fetches the playlists. [download] fetches a playlist,
    a logo or a schedule into a file, as {!Guitype_web.download}. Times are said
    [zone] seconds ahead of UTC, and the window's is read again as [mono_clock]
    goes. Schedules are read on another of [domains]. What is kept goes in a
    folder of Telly's in [settings], and what can be fetched again in one in
    [cache]. *)
