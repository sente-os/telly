type t = nativeint

external create_ : unit -> t = "telly_feed_create"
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
