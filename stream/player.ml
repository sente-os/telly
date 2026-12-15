type handle = nativeint
type state = Idle | Opening | Playing | Ended | Failed of string
type picture = { width : int; height : int; pixels : string }

external create_ : Unix.file_descr -> handle = "telly_player_create"

external start_ : handle -> Feed.t -> Feed.t option -> unit
  = "telly_player_start"

external stop_ : handle -> unit = "telly_player_stop"
external close_ : handle -> unit = "telly_player_close"
external volume_ : handle -> float -> unit = "telly_player_volume"
external state_ : handle -> int * string = "telly_player_state"
external take_ : handle -> picture option = "telly_player_take"

type t = {
  handle : handle;
  readable : Unix.file_descr;
  signal : Unix.file_descr;
  happened : Eio.Condition.t;
  mutable told : state;
}

let create () =
  let readable, signal = Unix.pipe ~cloexec:true () in
  Unix.set_nonblock signal;
  {
    handle = create_ signal;
    readable;
    signal;
    happened = Eio.Condition.create ();
    told = Idle;
  }

let rec listen t buffer =
  Eio_unix.await_readable t.readable;
  ignore (Unix.read t.readable buffer 0 (Bytes.length buffer) : int);
  Eio.Condition.broadcast t.happened;
  listen t buffer

let run t =
  Fun.protect
    ~finally:(fun () ->
      close_ t.handle;
      Unix.close t.signal;
      Unix.close t.readable)
    (fun () -> listen t (Bytes.create 256))

let state t =
  match state_ t.handle with
  | 1, _ -> Opening
  | 2, _ -> Playing
  | 3, _ -> Ended
  | 4, why -> Failed why
  | _ -> Idle

let start t ?sound feed =
  start_ t.handle feed sound;
  Eio.Condition.broadcast t.happened

let stop t =
  stop_ t.handle;
  Eio.Condition.broadcast t.happened

let rec await_over t =
  match state t with
  | (Idle | Ended | Failed _) as state -> state
  | Opening | Playing ->
      Eio.Condition.await_no_mutex t.happened;
      await_over t

let set_volume t volume = volume_ t.handle volume

type event = Picture of picture | State of state

let same a b =
  match (a, b) with
  | Idle, Idle | Opening, Opening | Playing, Playing | Ended, Ended -> true
  | Failed a, Failed b -> String.equal a b
  | (Idle | Opening | Playing | Ended | Failed _), _ -> false

let rec await t =
  let now = state t in
  if not (same now t.told) then (
    t.told <- now;
    State now)
  else
    match take_ t.handle with
    | Some picture -> Picture picture
    | None ->
        Eio.Condition.await_no_mutex t.happened;
        await t
