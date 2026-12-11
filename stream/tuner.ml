module Hls = Channels.Hls
module Playlist = Channels.Playlist

type error = [ Line.error | Hls.error | `Broadcast of string ]

let error_to_string : error -> string = function
  | #Line.error as e -> Line.error_to_string e
  | #Hls.error as e -> Hls.error_to_string e
  | `Broadcast why -> why

let ( let* ) = Result.bind

(* The finest picture a Raspberry Pi 4 decodes and scales in time. *)
let tallest = 720

(* How often on end something may fail before the broadcast has. *)
let patience = 5

(* Where one of its streams is listed, and how far it has been followed. *)
type track = { address : string; after : int option }
type follower = { line : Line.t; keys : (string, string) Hashtbl.t }

let key_of follower (key : Hls.key) =
  match Hashtbl.find_opt follower.keys key.address with
  | Some found -> Ok (found, key.vector)
  | None ->
      let* { Line.body; _ } = Line.get follower.line key.address in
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
        Line.fetch follower.line feed ?part ?cipher address
    | Some _ | None -> Ok ()
  in
  Line.fetch follower.line feed ?part:segment.part ?cipher segment.address

type stopped = Ended | Cut of int  (** Before the segment after that one. *)

let media follower address =
  let* found = Line.look follower.line address in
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

let both a b =
  match Eio.Fiber.pair a b with
  | (Error _ as e), _ | _, (Error _ as e) -> e
  | Ok a, Ok b -> Ok (a, Some b)

(* From the list of its variants, or the list itself, or no list at all. *)
type source =
  | Direct of string
  | Listed of { picture : string; sound : string option }

let find line address =
  let* found = Line.look line address in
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

let connection (channel : Playlist.channel) f =
  Line.with_ ?user_agent:channel.user_agent ?referrer:channel.referrer f

(* The player's, whatever else goes on. *)
let until_over player f =
  Eio.Fiber.first
    (fun () ->
      let* stopped = f () in
      (* What has come is watched to its end. *)
      match Player.await_over player with
      | Failed why -> Error (`Broadcast why)
      | Idle | Opening | Playing | Ended -> Ok (Some stopped))
    (fun () ->
      match Player.await_over player with
      | Failed why -> Error (`Broadcast why)
      | Idle | Opening | Playing | Ended -> Ok None)

let watch player ~mono_clock (channel : Playlist.channel) =
  connection channel @@ fun line ->
  connection channel @@ fun sound_line ->
  let follower line = { line; keys = Hashtbl.create 4 } in
  let pictures = follower line and sounds = follower sound_line in
  let* source = find line channel.address in
  match source with
  | Direct address ->
      Feed.with_ @@ fun feed ->
      Player.start player feed;
      let* (_ : unit option) =
        until_over player (fun () ->
            let* () = Line.fetch line feed address in
            Feed.finish feed;
            Ok ())
      in
      Ok ()
  | Listed { picture; sound } ->
      let rec go ~after ~sound_after ~lost =
        let stopped =
          Feed.with_ @@ fun feed ->
          Feed.with_ @@ fun sound_feed ->
          Player.start player
            ?sound:(Option.map (fun _ -> sound_feed) sound)
            feed;
          until_over player (fun () ->
              let follow follower feed track () =
                let* stopped = follow follower feed ~mono_clock track in
                Feed.finish feed;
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
