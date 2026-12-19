(* A broadcast followed, on a network, a player and a clock that are not
   there. *)

module Tuner = Stream.Tuner
module Player = Stream.Player

type feed = { mutable parts : string list; mutable finished : bool }

type world = {
  pages : (string, string list) Hashtbl.t;
      (** What an address answers, each once, and the last from then on. *)
  broken : (string, unit) Hashtbl.t;  (** What cannot be had. *)
  asked : string list ref;  (** Newest first, as all here. *)
  sessions : (feed * feed option) list ref;  (** What the player was given. *)
  mutable state : Player.state;
  changed : Eio.Condition.t;
  given : feed Eio.Stream.t;  (** Whole, and to be played to its end. *)
}

exception Not_here of string

let say world state =
  world.state <- state;
  Eio.Condition.broadcast world.changed

let network ?(broken = []) pages =
  let table = Hashtbl.create 8 and lost = Hashtbl.create 8 in
  List.iter
    (fun (address, answers) -> Hashtbl.replace table address answers)
    pages;
  List.iter (fun address -> Hashtbl.replace lost address ()) broken;
  {
    pages = table;
    broken = lost;
    asked = ref [];
    sessions = ref [];
    state = Idle;
    changed = Eio.Condition.create ();
    given = Eio.Stream.create 1;
  }

let refused = Error (`Line "It is refused.")

let answer world address =
  world.asked := address :: !(world.asked);
  if Hashtbl.mem world.broken address then refused
  else
    match Hashtbl.find_opt world.pages address with
    | Some [ last ] -> Ok last
    | Some (next :: rest) ->
        Hashtbl.replace world.pages address rest;
        Ok next
    | Some [] | None -> raise (Not_here address)

(* A player that plays what it is given to its end, unless [on_part] says what
   else becomes of it. *)
let outside ?(on_part = fun _world _part -> ()) world : feed Tuner.outside =
  let rec await_over () =
    match world.state with
    | (Idle | Ended | Failed _) as state -> state
    | Opening | Playing ->
        Eio.Condition.await_no_mutex world.changed;
        await_over ()
  in
  {
    look =
      (fun address ->
        Result.map
          (fun body ->
            if String.starts_with ~prefix:"#EXTM3U" body then
              Stream.Line.Playlist { body; address }
            else Endless address)
          (answer world address));
    get =
      (fun address ->
        Result.map
          (fun body : Stream.Line.document -> { body; address })
          (answer world address));
    fetch =
      (fun feed ?part ?cipher address ->
        world.asked := address :: !(world.asked);
        if Hashtbl.mem world.broken address then refused
        else
          let said =
            Filename.basename address
            ^ Option.fold part ~none:"" ~some:(fun (p : Channels.Hls.bytes) ->
                Printf.sprintf " %d+%d" p.first p.length)
            ^ Option.fold cipher ~none:"" ~some:(fun (key, _vector) ->
                " by " ^ key)
          in
          feed.parts <- said :: feed.parts;
          on_part world said;
          Eio.Fiber.yield ();
          Ok ());
    with_feed = (fun f -> f { parts = []; finished = false });
    finish =
      (fun feed ->
        feed.finished <- true;
        match !(world.sessions) with
        | (pictures, sound) :: _
          when pictures.finished
               && Option.fold sound ~none:true ~some:(fun s -> s.finished) ->
            Eio.Stream.add world.given pictures
        | _ :: _ | [] -> ());
    start =
      (fun ?sound feed ->
        world.sessions := (feed, sound) :: !(world.sessions);
        say world Playing);
    await_over;
  }

let address = "http://tv/list.m3u8"

(* How it ended, and how long that took. *)
let watch ?on_part ?(address = address) world =
  Eio_mock.Backend.run_full @@ fun env ->
  let begun = Eio.Time.Mono.now env#mono_clock in
  let rec play () =
    let feed = Eio.Stream.take world.given in
    Eio.Time.Mono.sleep_span env#mono_clock Mtime.Span.(1 * s);
    (match !(world.sessions) with
    | (pictures, _) :: _ when pictures == feed -> say world Ended
    | _ :: _ | [] -> ());
    play ()
  in
  let said =
    Eio.Fiber.first play (fun () ->
        Tuner.watch_with ~mono_clock:env#mono_clock address
          (outside ?on_part world))
  in
  ( Result.map_error Tuner.error_to_string said,
    Mtime.span begun (Eio.Time.Mono.now env#mono_clock) )

let list ?(first = 0) ?(ended = false) lines =
  Printf.sprintf
    "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXT-X-MEDIA-SEQUENCE:%d\n%s\n%s" first
    (String.concat "\n" lines)
    (if ended then "#EXT-X-ENDLIST" else "")

let parts (feed : feed) = List.rev feed.parts
let check_end = Alcotest.(check (result unit string))

let given what world expected =
  Alcotest.(check (list (list string)))
    what expected
    (List.rev_map (fun (pictures, _) -> parts pictures) !(world.sessions))

let endless () =
  let world = network [ (address, [ "GGGG" ]) ] in
  let said, _ = watch world in
  check_end "ended" (Ok ()) said;
  given "as it comes" world [ [ "list.m3u8" ] ]

(* A list that ends what is watched, so that a test need not go on. *)
let protected = "#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://x\"\n"

let check_protected =
  check_end "until it was protected"
    (Error "It is encrypted for its own players alone.")

let grows () =
  let first = list ~first:1 [ "1.ts"; "2.ts"; "3.ts"; "4.ts"; "5.ts" ] in
  let more = list ~first:3 [ "3.ts"; "4.ts"; "5.ts"; "6.ts" ] in
  let world =
    network
      [
        ( address,
          (* The first is read once to find what it is. *)
          [
            first;
            first;
            more;
            more;
            list ~first:7 [ "7.ts"; "8.ts" ];
            protected;
          ] );
      ]
  in
  let said, took = watch world in
  check_protected said;
  given "the last three, then each once" world
    [ [ "3.ts"; "4.ts"; "5.ts"; "6.ts"; "7.ts"; "8.ts" ] ];
  Alcotest.(check int64)
    "half a segment between its lists, in seconds" 8L
    (Int64.div (Mtime.Span.to_uint64_ns took) 1_000_000_000L)

let not_had () =
  let first = list [ "1.ts"; "2.ts"; "3.ts" ] in
  let world =
    network ~broken:[ "http://tv/2.ts" ]
      [ (address, [ first; first; protected ]) ]
  in
  let said, _ = watch world in
  check_protected said;
  given "without the one that cannot be had" world [ [ "1.ts"; "3.ts" ] ];
  let many = List.init 9 (Printf.sprintf "%d.ts") in
  let world =
    network
      ~broken:(List.map (fun name -> "http://tv/" ^ name) many)
      [ (address, [ list ~ended:true many ]) ]
  in
  let said, _ = watch world in
  check_end "none can be had" (Error "It is refused.") said;
  Alcotest.(check int)
    "asked for before it gave up" 6
    (List.length (List.filter (String.ends_with ~suffix:".ts") !(world.asked)))

let no_list () =
  let world = network ~broken:[ address ] [] in
  let said, _ = watch world in
  check_end "not found" (Error "It is refused.") said;
  Alcotest.(check int) "never played" 0 (List.length !(world.sessions));
  let world =
    network
      [ (address, [ list [ "1.ts" ]; list [ "1.ts" ]; "<html>No.</html>" ]) ]
  in
  let said, took = watch world in
  check_end "no list any more" (Error "Its server did not send a broadcast.")
    said;
  given "what there was" world [ [ "1.ts" ] ];
  Alcotest.(check int64)
    "asked for again a second apart, five times" 7L
    (Int64.div (Mtime.Span.to_uint64_ns took) 1_000_000_000L)

let variants =
  "#EXTM3U\n\
   #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",DEFAULT=YES,URI=\"sound.m3u8\"\n\
   #EXT-X-STREAM-INF:BANDWIDTH=9000000,RESOLUTION=1920x1080,AUDIO=\"a\"\n\
   1080.m3u8\n\
   #EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1280x720,AUDIO=\"a\"\n\
   720.m3u8\n\
   #EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360,AUDIO=\"a\"\n\
   360.m3u8\n"

let apart () =
  let world =
    network
      [
        (address, [ variants ]);
        ("http://tv/720.m3u8", [ list [ "p1.ts"; "p2.ts" ]; protected ]);
        ("http://tv/sound.m3u8", [ list [ "s1.aac"; "s2.aac" ]; protected ]);
      ]
  in
  let said, _ = watch world in
  check_protected said;
  given "the finest a small computer plays" world [ [ "p1.ts"; "p2.ts" ] ];
  Alcotest.(check (list (option (list string))))
    "and its sound"
    [ Some [ "s1.aac"; "s2.aac" ] ]
    (List.map (fun (_, sound) -> Option.map parts sound) !(world.sessions))

let ends () =
  let world = network [ (address, [ list ~ended:true [ "1.ts"; "2.ts" ] ]) ] in
  let said, _ = watch world in
  check_end "ended" (Ok ()) said;
  given "played once" world [ [ "1.ts"; "2.ts" ] ]

let cut () =
  let lines = [ "1.ts"; "#EXT-X-DISCONTINUITY"; "2.ts"; "3.ts" ] in
  let world =
    network [ (address, [ list lines; list lines; list lines; protected ]) ]
  in
  let said, _ = watch world in
  check_protected said;
  given "begun again after the cut" world [ [ "1.ts" ]; [ "2.ts"; "3.ts" ] ]

let sound_lost () =
  let world =
    network ~broken:[ "http://tv/sound.m3u8" ]
      [ (address, [ variants ]); ("http://tv/720.m3u8", [ list [ "p1.ts" ] ]) ]
  in
  let said, _ = watch world in
  check_end "said, though the picture goes on" (Error "It is refused.") said

let enciphered () =
  let lines =
    [
      "#EXT-X-MAP:URI=\"start.mp4\",BYTERANGE=\"9@0\"";
      "#EXT-X-KEY:METHOD=AES-128,URI=\"key\"";
      "1.ts";
      "2.ts";
      "#EXT-X-BYTERANGE:5@7";
      "3.ts";
    ]
  in
  let world =
    network
      [
        (address, [ list lines; list lines; protected ]);
        ("http://tv/key", [ "K" ]);
      ]
  in
  let said, _ = watch world in
  check_protected said;
  given "its start once, and each deciphered" world
    [ [ "start.mp4 0+9 by K"; "1.ts by K"; "2.ts by K"; "3.ts 7+5 by K" ] ];
  Alcotest.(check int)
    "the key is asked for once" 1
    (List.length (List.filter (String.equal "http://tv/key") !(world.asked)))

let not_played () =
  let world = network [ (address, [ list [ "1.ts"; "2.ts" ] ]) ] in
  let why = "It sends nothing this computer can play." in
  let said, _ =
    watch world ~on_part:(fun world _part -> say world (Failed why))
  in
  check_end "why" (Error why) said

let loses_its_way () =
  let world = network [ (address, [ list [ "1.ts"; "2.ts" ] ]) ] in
  let said, took = watch world ~on_part:(fun world _part -> say world Ended) in
  check_end "given up" (Error "It was cut off.") said;
  Alcotest.(check int) "begun" 6 (List.length !(world.sessions));
  Alcotest.(check int64)
    "a second apart" 5L
    (Int64.div (Mtime.Span.to_uint64_ns took) 1_000_000_000L)

let () =
  let case name f = Alcotest.test_case name `Quick f in
  Alcotest.run "tuner"
    [
      ( "tuner",
        [
          case "a stream of its own" endless;
          case "a list that grows" grows;
          case "segments that cannot be had" not_had;
          case "a list that cannot be had" no_list;
          case "a picture and its sound apart" apart;
          case "enciphered, with a start" enciphered;
          case "what the player cannot play" not_played;
          case "a player that loses its way" loses_its_way;
          case "one that ends" ends;
          case "one that is cut" cut;
          case "its sound lost" sound_lost;
        ] );
    ]
