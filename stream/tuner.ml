module Hls = Channels.Hls
module Playlist = Channels.Playlist

type error = [ Line.error | Hls.error | `Broadcast of string ]

let error_to_string : error -> string = function
  | #Line.error as e -> Line.error_to_string e
  | #Hls.error as e -> Hls.error_to_string e
  | `Broadcast why -> why

type 'feed outside = {
  look : string -> (Line.found, error) result;
  get : string -> (Line.document, error) result;
  fetch :
    'feed ->
    ?part:Hls.bytes ->
    ?cipher:string * string ->
    string ->
    (unit, error) result;
  with_feed : 'a. ('feed -> 'a) -> 'a;
  finish : 'feed -> unit;
  start : ?sound:'feed -> 'feed -> unit;
  await_over : unit -> Player.state;
}

let ( let* ) = Result.bind

(* The finest picture a Raspberry Pi 4 decodes and scales in time. *)
let tallest = 720

(* How often on end something may fail before the broadcast has. *)
let patience = 5

(* Where one of its streams is listed, and how far it has been followed. *)
type track = { address : string; after : int option }

type 'feed follower = {
  outside : 'feed outside;
  keys : (string, string) Hashtbl.t;
}

let key_of follower (key : Hls.key) =
  match Hashtbl.find_opt follower.keys key.address with
  | Some found -> Ok (found, key.vector)
  | None ->
      let* { Line.body; _ } = follower.outside.get key.address in
      Hashtbl.replace follower.keys key.address body;
      Ok (body, key.vector)

let fetch follower feed ~start (segment : Hls.segment) =
  let* cipher =
    match segment.key with
    | None -> Ok None
    | Some key -> Result.map Option.some (key_of follower key)
  in
  let* () =
    match segment.start with
    | Some (address, part)
      when not (Option.equal String.equal start (Some address)) ->
        follower.outside.fetch feed ?part ?cipher address
    | Some _ | None -> Ok ()
  in
  follower.outside.fetch feed ?part:segment.part ?cipher segment.address

type stopped = Ended | Cut of int  (** Before the segment after that one. *)

let media follower address =
  let* found = follower.outside.look address in
  match found with
  | Endless _ -> Error (`Hls `Not_a_playlist)
  | Playlist { body; address } -> (
      let* parsed = Hls.parse ~base:address body in
      match parsed with
      | Media media -> Ok media
      | Variants _ -> Error (`Hls `Not_a_playlist))

(* Into the feed until the broadcast ends or is cut. *)
let follow follower feed ~mono_clock track =
  let rec list ~after ~start ~fed ~missed =
    match media follower track.address with
    | Error (`Hls `Protected) as e -> e
    | Error _ as e when missed >= patience -> e
    | Error _ ->
        Eio.Time.Mono.sleep_span mono_clock Mtime.Span.(1 * s);
        list ~after ~start ~fed ~missed:(missed + 1)
    | Ok media -> each media ~after ~start ~fed ~missed (Hls.next ~after media)
  and each media ~after ~start ~fed ~missed = function
    | (segment : Hls.segment) :: _ when segment.cut && fed ->
        Ok (Cut (segment.number - 1))
    | segment :: rest -> (
        match fetch follower feed ~start segment with
        | Ok () ->
            each media ~after:(Some segment.number)
              ~start:(Option.map fst segment.start)
              ~fed:true ~missed:0 rest
        | Error _ as e when missed >= patience -> e
        | Error _ ->
            each media ~after:(Some segment.number) ~start ~fed
              ~missed:(missed + 1) rest)
    | [] when media.ended -> Ok Ended
    | [] ->
        (* Half the longest segment, as RFC 8216's section 6.3.4 has it of a
           list that has not changed, and no more than a little. *)
        let half = Mtime.Span.to_float_ns media.longest /. 2. in
        let wait =
          Option.value
            ~default:Mtime.Span.(1 * s)
            (Mtime.Span.of_float_ns (Float.max 5e8 (Float.min 3e9 half)))
        in
        Eio.Time.Mono.sleep_span mono_clock wait;
        list ~after ~start ~fed ~missed
  in
  list ~after:track.after ~start:None ~fed:false ~missed:0

(* Until both have stopped, or either fails: the other may go on for ever. *)
let both a b =
  let failed, fail = Eio.Promise.create () in
  let said f () =
    let said = f () in
    (match said with
    | Error why -> ignore (Eio.Promise.try_resolve fail why : bool)
    | Ok _ -> ());
    said
  in
  Eio.Fiber.first
    (fun () ->
      match Eio.Fiber.pair (said a) (said b) with
      | (Error _ as e), _ | _, (Error _ as e) -> e
      | Ok a, Ok b -> Ok (a, Some b))
    (fun () -> Error (Eio.Promise.await failed))

(* From the list of its variants, or the list itself, or no list at all. *)
type source =
  | Direct of string
  | Listed of { picture : string; sound : string option }

let find outside address =
  let* found = outside.look address in
  match found with
  | Endless address -> Ok (Direct address)
  | Playlist { body; address } -> (
      let* parsed = Hls.parse ~base:address body in
      match parsed with
      | Media _ -> Ok (Listed { picture = address; sound = None })
      | Variants variants -> (
          match Hls.best ~height:tallest variants with
          | Some { address; sound; _ } ->
              Ok
                (Listed
                   {
                     picture = address;
                     (* The sound alone, where there is no picture. *)
                     sound =
                       (match sound with
                       | Some sound when String.equal sound address -> None
                       | Some _ | None -> sound);
                   })
          | None -> Error (`Hls `Not_a_playlist)))

(* Until the player is over, whatever else goes on, or [f] fails: how [f]
   stopped, if it had, as what has come is watched to its end. *)
let until_over outside f =
  let stopped = ref None in
  Eio.Fiber.first
    (fun () ->
      let* how = f () in
      stopped := Some how;
      Eio.Fiber.await_cancel ())
    (fun () ->
      match outside.await_over () with
      | Failed why -> Error (`Broadcast why)
      | Idle | Opening | Playing | Ended -> Ok !stopped)

let watch_with ~mono_clock address outside =
  let follower () = { outside; keys = Hashtbl.create 4 } in
  let pictures = follower () and sounds = follower () in
  let* source = find outside address in
  match source with
  | Direct address ->
      outside.with_feed @@ fun feed ->
      outside.start feed;
      let* (_ : unit option) =
        until_over outside (fun () ->
            let* () = outside.fetch feed address in
            outside.finish feed;
            Ok ())
      in
      Ok ()
  | Listed { picture; sound } ->
      let rec go ~after ~sound_after ~lost =
        let stopped =
          outside.with_feed @@ fun feed ->
          outside.with_feed @@ fun sound_feed ->
          outside.start ?sound:(Option.map (fun _ -> sound_feed) sound) feed;
          until_over outside (fun () ->
              let follow follower feed track () =
                let* stopped = follow follower feed ~mono_clock track in
                outside.finish feed;
                Ok stopped
              in
              let shown = follow pictures feed { address = picture; after } in
              match sound with
              | None -> Result.map (fun s -> (s, None)) (shown ())
              | Some address ->
                  both shown
                    (follow sounds sound_feed { address; after = sound_after }))
        in
        let* stopped = stopped in
        match stopped with
        | Some (Ended, _) -> Ok ()
        | Some (Cut after, sound) ->
            let sound_after =
              match sound with
              | Some (Cut after) -> Some after
              | Some Ended | None -> None
            in
            go ~after:(Some after) ~sound_after ~lost:0
        (* The player lost its way in it. *)
        | None when lost < patience ->
            Eio.Time.Mono.sleep_span mono_clock Mtime.Span.(1 * s);
            go ~after:None ~sound_after:None ~lost:(lost + 1)
        | None -> Error (`Broadcast "It was cut off.")
      in
      go ~after:None ~sound_after:None ~lost:0

let watch player ~web ~now ~mono_clock (channel : Playlist.channel) =
  let line =
    Line.create web ~now ?user_agent:channel.user_agent
      ?referrer:channel.referrer ()
  in
  watch_with ~mono_clock channel.address
    {
      look = Line.look line;
      get = Line.get line;
      fetch = (fun feed ?part ?cipher -> Line.fetch line feed ?part ?cipher);
      with_feed = Feed.with_;
      finish = Feed.finish;
      start = (fun ?sound feed -> Player.start player ?sound feed);
      await_over = (fun () -> Player.await_over player);
    }
