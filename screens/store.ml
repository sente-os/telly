(* What Telly keeps between its runs: its playlists and what is a favorite,
   in its settings, and what it has fetched, in its cache. *)

module Haiku = Guitype_haiku
module Web = Guitype_web

type source = {
  name : string;
  address : string; (* on the web, or a file *)
  enabled : bool;
}

(* Public channels alone, none for adults, by country: what Hypnotix too
   begins with. *)
let first =
  {
    name = "Free-TV";
    address =
      "https://raw.githubusercontent.com/Free-TV/IPTV/master/playlist.m3u8";
    enabled = true;
  }

type download =
  ?timeout:Mtime.Span.t ->
  url:string ->
  string ->
  (Web.outcome, Web.error) result

type t = {
  download : download;
  now : unit -> Ptime.t;
  settings : string;
  lists : string;
  logos : string;
  schedules : string;
}

let folder path =
  (match Sys.mkdir path 0o755 with () -> () | exception Sys_error _ -> ());
  path

let make ~download ~now ~settings ~cache =
  let settings = folder (Filename.concat settings "Telly") in
  let cache = folder (Filename.concat cache "Telly") in
  {
    download;
    now;
    settings;
    lists = folder (Filename.concat cache "Playlists");
    logos = folder (Filename.concat cache "Logos");
    schedules = folder (Filename.concat cache "Schedules");
  }

let complain what = function
  | Ok () -> ()
  | Error e ->
      Logging.warn (fun m ->
          m "could not keep %s: %s" what (Haiku.error_to_string e))

let sources t =
  match Haiku.Message.read (Filename.concat t.settings "Playlists") with
  | Error (`Storage _) -> [ first ]
  | Ok message ->
      List.filter_map
        (function
          | Haiku.Message.Message fields -> (
              match
                ( Haiku.Message.find "name" fields,
                  Haiku.Message.find "address" fields )
              with
              | [ String name ], [ String address ] ->
                  let enabled =
                    match Haiku.Message.find "enabled" fields with
                    | [ Bool enabled ] -> enabled
                    | _ -> true
                  in
                  Some { name; address; enabled }
              | _, _ -> None)
          | _ -> None)
        (Haiku.Message.find "playlist" message)

let keep_sources t sources =
  complain "the playlists"
    (Haiku.Message.write
       (Filename.concat t.settings "Playlists")
       (List.map
          (fun { name; address; enabled } ->
            ( "playlist",
              Haiku.Message.Message
                [
                  ("name", String name);
                  ("address", String address);
                  ("enabled", Bool enabled);
                ] ))
          sources))

let favorites t =
  match Haiku.Message.read (Filename.concat t.settings "Favorites") with
  | Error (`Storage _) -> []
  | Ok message ->
      List.filter_map
        (function Haiku.Message.String address -> Some address | _ -> None)
        (Haiku.Message.find "address" message)

let keep_favorites t favorites =
  complain "the favorites"
    (Haiku.Message.write
       (Filename.concat t.settings "Favorites")
       (List.map
          (fun address -> ("address", Haiku.Message.String address))
          favorites))

let fetched folder address =
  Filename.concat folder (Digest.to_hex (Digest.string address))

let read path =
  match In_channel.with_open_bin path In_channel.input_all with
  | text -> Some text
  | exception Sys_error _ -> None

let is_web { address; _ } = Channels.Address.is_web address

(* The text of a playlist as it is here now. *)
let kept t source =
  read
    (if is_web source then fetched t.lists source.address else source.address)

let fetch t source =
  if not (is_web source) then Ok ()
  else
    let path = fetched t.lists source.address in
    match t.download ~url:source.address path with
    | Ok Fetched -> Ok ()
    | Ok Not_found -> Error "There is nothing at that address."
    | Error (`Download _ as e) -> Error (Web.error_to_string e)

type logo = Unknown | Nothing | Picture of string

(* An empty file says that there is nothing to show. *)
let logo t address =
  let path = fetched t.logos address in
  match In_channel.with_open_bin path In_channel.length with
  | 0L -> Nothing
  | _ -> Picture path
  | exception Sys_error _ -> Unknown

(* In a file of its own first, as the one it replaces may be being read. *)
let blank path =
  let fresh = path ^ ".blank" in
  match
    Out_channel.with_open_bin fresh (fun _ -> ());
    Sys.rename fresh path
  with
  | () -> ()
  | exception Sys_error why ->
      Logging.warn (fun m -> m "could not keep a logo: %s" why)

(* Some servers answer with a picture that says they will not show the one
   asked for: the same for every address, so one that comes twice is none. *)
let fetch_logo t =
  let first_at = Hashtbl.create 256 in
  fun address ->
    let path = fetched t.logos address in
    match t.download ~url:address path with
    | Ok Not_found | Error (`Download _) -> false
    | Ok Fetched -> (
        match read path with
        | None -> false
        | Some picture ->
            let digest = Digest.string picture in
            (match Hashtbl.find_opt first_at digest with
            | Some first ->
                blank first;
                blank path
            | None ->
                Hashtbl.replace first_at digest path;
                if not (Channels.Png.sound picture) then blank path);
            true)

(* The schedules of a playlist, whose text is given. *)
let schedules source text =
  Channels.Playlist.schedules text
  @
  if String.equal source.address first.address then
    (* Which that list has the channels of, and forgets. *)
    [ "https://epgshare01.online/epgshare01/epg_ripper_UA1.xml.gz" ]
  else []

let a_while = 6. *. 3600.

(* A schedule as it is now, or as it was a while ago. *)
let schedule t address =
  let path = fetched t.schedules address in
  let is_fresh () =
    match Unix.stat path with
    | { Unix.st_mtime; _ } ->
        let age = Ptime.to_float_s (t.now ()) -. st_mtime in
        Float.compare age 0. >= 0 && Float.compare age a_while < 0
    | exception Unix.Unix_error _ -> false
  in
  if is_fresh () then Some path
  else
    match t.download ~timeout:Mtime.Span.(2 * min) ~url:address path with
    | Ok Fetched -> Some path
    | Ok Not_found | Error (`Download _) ->
        if Sys.file_exists path then Some path else None
