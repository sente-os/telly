type t = nativeint

external create_ : unit -> t = "telly_feed_create"
external append_ : t -> string -> bool = "telly_feed_append"
external finish : t -> unit = "telly_feed_finish"
external stop : t -> unit = "telly_feed_stop"
external drop_ : t -> unit = "telly_feed_drop"

let with_ f =
  let feed = create_ () in
  Fun.protect
    ~finally:(fun () ->
      stop feed;
      drop_ feed)
    (fun () -> f feed)

let append feed data = Eio_unix.run_in_systhread (fun () -> append_ feed data)

(* A system thread runs to its end whatever becomes of its fiber, so one that
   waits for room is told to end. *)
let filling feed f =
  let over = ref false in
  Eio.Fiber.first
    (fun () ->
      let result = f () in
      over := true;
      result)
    (fun () ->
      Fun.protect Eio.Fiber.await_cancel ~finally:(fun () ->
          if not !over then stop feed))
