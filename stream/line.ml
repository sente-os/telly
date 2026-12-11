module Hls = Channels.Hls

type t = nativeint
type error = [ `Line of string ]

let error_to_string (`Line why) = why

external create_ : string -> string -> t = "telly_line_create"
external begin_ : t -> unit = "telly_line_begin"
external stop_ : t -> unit = "telly_line_stop"
external drop_ : t -> unit = "telly_line_drop"

external get_ : t -> string -> bool -> string * string * string * bool
  = "telly_line_get"

external fetch_ : t -> Feed.t -> string -> string -> string * string -> string
  = "telly_line_fetch"

(* Many servers refuse a player they do not know the kind of. *)
let agent = "Mozilla/5.0 (compatible; Telly)"

let with_ ?(user_agent = agent) ?(referrer = "") f =
  let line = create_ user_agent referrer in
  Fun.protect ~finally:(fun () -> drop_ line) (fun () -> f line)

(* A system thread runs to its end whatever becomes of its fiber, so one that
   is cancelled is told to end. *)
let work line ~stop f =
  begin_ line;
  let over = ref false in
  let result =
    Eio.Fiber.first
      (fun () ->
        let result = Eio_unix.run_in_systhread f in
        over := true;
        result)
      (fun () ->
        Fun.protect Eio.Fiber.await_cancel ~finally:(fun () ->
            if not !over then (
              stop_ line;
              stop ())))
  in
  Eio.Fiber.check ();
  result

type document = { body : string; address : string }

let ask line address ~playlist =
  match work line ~stop:ignore (fun () -> get_ line address playlist) with
  | "", body, address, endless -> Ok ({ body; address }, endless)
  | why, _, _, _ -> Error (`Line why)

let get line address =
  Result.map (fun (found, _) -> found) (ask line address ~playlist:false)

type found = Playlist of document | Endless of string

let look line address =
  Result.map
    (fun (found, endless) ->
      if endless then Endless found.address else Playlist found)
    (ask line address ~playlist:true)

let fetch line feed ?part ?(cipher = ("", "")) address =
  let range =
    match part with
    | Some { Hls.first; length } ->
        Printf.sprintf "%d-%d" first (first + length - 1)
    | None -> ""
  in
  match
    work line
      ~stop:(fun () -> Feed.stop feed)
      (fun () -> fetch_ line feed address range cipher)
  with
  | "" -> Ok ()
  | why -> Error (`Line why)
