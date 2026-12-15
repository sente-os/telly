(** What is watched, one broadcast at a time, through Haiku's Media Kit. Its
    threads wait for no fiber, and its pictures keep time with its sound. Used
    in a program guitype runs, or another that has a [BApplication]. *)

type t

val create : unit -> t

val run : t -> 'a
(** Tells of what happens to it until cancelled, then stops it for good and
    waits until its threads and its sound are done; what is started after that
    is not played. Run it in a fiber of the window's: the Media Kit takes away
    what they play on as the program's [BApplication] goes. *)

type state =
  | Idle
  | Opening  (** Waiting for enough of it. *)
  | Playing
  | Ended
  | Failed of string  (** Why. *)

val start : t -> ?sound:Feed.t -> Feed.t -> unit
(** In place of what was watched; [sound] when it comes apart. *)

val stop : t -> unit

val await_over : t -> state
(** Waits for {!Ended} or {!Failed}, or {!Idle}. *)

val set_volume : t -> float -> unit
(** From 0 to 1. *)

type picture = {
  width : int;
  height : int;
  pixels : string;  (** [B_RGB32]: four bytes each, row by row. *)
}

type event = Picture of picture | State of state

val await : t -> event
(** The next picture, at the time it is to be shown, or a state there is not the
    same as the last. One picture not awaited in time is left out. Only one
    fiber waits at a time. *)
