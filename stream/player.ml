type handle = nativeint
type state = Idle | Opening | Playing | Ended | Failed of string
type picture = { width : int; height : int; pixels : string }

external create_ : Unix.file_descr -> handle = "telly_player_create"

external start_ : handle -> Feed.t -> Feed.t option -> unit
  = "telly_player_start"

external stop_ : handle -> unit = "telly_player_stop"
external volume_ : handle -> float -> unit = "telly_player_volume"
external state_ : handle -> int * string = "telly_player_state"
external take_ : handle -> picture option = "telly_player_take"

type t = { handle : handle; happened : Eio.Condition.t; mutable told : state }

let rec listen t readable buffer =
  Eio_unix.await_readable readable;
  ignore (Unix.read readable buffer 0 (Bytes.length buffer) : int);
  Eio.Condition.broadcast t.happened;
  listen t readable buffer

let create ~sw =
  let readable, signal = Unix.pipe ~cloexec:true () in
  Unix.set_nonblock signal;
  (* The player is the program's to its end, as its threads may be. *)
  let t =
    { handle = create_ signal; happened = Eio.Condition.create (); told = Idle }
  in
  Eio.Switch.on_release sw (fun () -> stop_ t.handle);
  Eio.Fiber.fork_daemon ~sw (fun () -> listen t readable (Bytes.create 256));
  t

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
