type bytes = { first : int; length : int }
type key = { address : string; vector : string }

type segment = {
  number : int;
  address : string;
  part : bytes option;
  duration : Mtime.Span.t;
  key : key option;
  start : (string * bytes option) option;
  cut : bool;
}

type media = { segments : segment list; longest : Mtime.Span.t; ended : bool }

type variant = {
  address : string;
  bandwidth : int;
  height : int option;
  sound : string option;
}

type t = Variants of variant list | Media of media
type error = [ `Hls of [ `Not_a_playlist | `Protected ] ]

let error_to_string : error -> string = function
  | `Hls `Not_a_playlist -> "Its server did not send a broadcast."
  | `Hls `Protected -> "It is encrypted for its own players alone."

let after ~prefix text =
  if String.starts_with ~prefix text then
    let n = String.length prefix in
    Some (String.sub text n (String.length text - n))
  else None

(* NAME=value,NAME="value, with commas" *)
let attributes text =
  let length = String.length text in
  let rec name from at found =
    if at >= length then found
    else if text.[at] = '=' then
      let key = String.trim (String.sub text from (at - from)) in
      if at + 1 < length && text.[at + 1] = '"' then
        quoted key (at + 2) (at + 2) found
      else plain key (at + 1) (at + 1) found
    else name from (at + 1) found
  and quoted key from at found =
    if at >= length then found
    else if text.[at] = '"' then
      let found = (key, String.sub text from (at - from)) :: found in
      match String.index_from_opt text at ',' with
      | Some comma -> name (comma + 1) (comma + 1) found
      | None -> found
    else quoted key from (at + 1) found
  and plain key from at found =
    if at >= length || text.[at] = ',' then
      name (at + 1) (at + 1) ((key, String.sub text from (at - from)) :: found)
    else plain key from (at + 1) found
  in
  name 0 0 []

let span text =
  match float_of_string_opt (String.trim text) with
  | Some seconds
    when Float.compare seconds 0. >= 0 && Float.compare seconds 86400. <= 0 ->
      Option.value
        (Mtime.Span.of_float_ns (seconds *. 1e9))
        ~default:Mtime.Span.zero
  | Some _ | None -> Mtime.Span.zero

let natural text =
  match int_of_string_opt (String.trim text) with
  | Some n when n >= 0 -> Some n
  | Some _ | None -> None

(* "length@first", or "length" of what follows the part before. *)
let part ~follows text =
  match String.split_on_char '@' text with
  | [ length ] ->
      Option.map (fun length -> { first = follows; length }) (natural length)
  | [ length; first ] -> (
      match (natural length, natural first) with
      | Some length, Some first -> Some { first; length }
      | _, _ -> None)
  | _ -> None

(* A segment's number is what it starts from when its key says nothing. *)
let vector_of_number number =
  String.init 16 (fun i ->
      if i < 8 then '\000' else Char.chr ((number lsr ((15 - i) * 8)) land 0xff))

let vector_of_hex text =
  let digits = String.sub text 2 (String.length text - 2) in
  let digits =
    String.make (Int.max 0 (32 - String.length digits)) '0' ^ digits
  in
  if
    String.length digits <> 32
    || not
         (String.for_all
            (function
              | '0' .. '9' | 'a' .. 'f' | 'A' .. 'F' -> true | _ -> false)
            digits)
  then None
  else
    Some
      (String.init 16 (fun i ->
           Char.chr (int_of_string ("0x" ^ String.sub digits (i * 2) 2))))

type sealed =
  | Open
  | Sealed of { address : string; vector : string option }
  | Protected

let sealed ~base text =
  let found = attributes text in
  match (List.assoc_opt "METHOD" found, List.assoc_opt "URI" found) with
  | Some "NONE", _ -> Open
  | Some "AES-128", Some uri when not (String.starts_with ~prefix:"skd:" uri) ->
      let vector =
        match List.assoc_opt "IV" found with
        | Some hex when String.length hex > 2 -> vector_of_hex hex
        | Some _ | None -> None
      in
      Sealed { address = Address.resolve ~base uri; vector }
  | _, _ -> Protected

type reading = {
  found : segment list; (* the last one first *)
  number : int;
  duration : Mtime.Span.t;
  part : bytes option;
  follows : int;
  seal : sealed;
  start : (string * bytes option) option;
  cut : bool;
  longest : Mtime.Span.t;
  ended : bool;
}

let media ~base lines =
  let line r line =
    let tag prefix = after ~prefix line in
    match line with
    | "#EXT-X-ENDLIST" -> { r with ended = true }
    | "#EXT-X-DISCONTINUITY" -> { r with cut = true }
    | _ -> (
        match
          ( tag "#EXTINF:",
            tag "#EXT-X-TARGETDURATION:",
            tag "#EXT-X-MEDIA-SEQUENCE:",
            tag "#EXT-X-BYTERANGE:",
            tag "#EXT-X-KEY:",
            tag "#EXT-X-MAP:" )
        with
        | Some text, _, _, _, _, _ ->
            let seconds =
              match String.index_opt text ',' with
              | Some at -> String.sub text 0 at
              | None -> text
            in
            { r with duration = span seconds }
        | _, Some text, _, _, _, _ -> { r with longest = span text }
        | _, _, Some text, _, _, _ ->
            { r with number = Option.value (natural text) ~default:0 }
        | _, _, _, Some text, _, _ ->
            { r with part = part ~follows:r.follows text }
        | _, _, _, _, Some text, _ -> { r with seal = sealed ~base text }
        | _, _, _, _, _, Some text ->
            let found = attributes text in
            {
              r with
              start =
                Option.map
                  (fun uri ->
                    ( Address.resolve ~base uri,
                      Option.bind
                        (List.assoc_opt "BYTERANGE" found)
                        (part ~follows:0) ))
                  (List.assoc_opt "URI" found);
            }
        | None, None, None, None, None, None ->
            if String.starts_with ~prefix:"#" line then r
            else
              let key =
                match r.seal with
                | Open | Protected -> None
                | Sealed { address; vector } ->
                    let vector =
                      match vector with
                      | Some vector -> vector
                      | None -> vector_of_number r.number
                    in
                    Some { address; vector }
              in
              let segment : segment =
                {
                  number = r.number;
                  address = Address.resolve ~base line;
                  part = r.part;
                  duration = r.duration;
                  key;
                  start = r.start;
                  cut = r.cut;
                }
              in
              {
                r with
                found = segment :: r.found;
                number = r.number + 1;
                follows =
                  Option.fold ~none:0 ~some:(fun p -> p.first + p.length) r.part;
                part = None;
                cut = false;
              })
  in
  let r =
    List.fold_left line
      {
        found = [];
        number = 0;
        duration = Mtime.Span.zero;
        part = None;
        follows = 0;
        seal = Open;
        start = None;
        cut = false;
        longest = Mtime.Span.(6 * s);
        ended = false;
      }
      lines
  in
  match r.seal with
  | Protected -> Error (`Hls `Protected)
  | Open | Sealed _ ->
      Ok
        (Media
           { segments = List.rev r.found; longest = r.longest; ended = r.ended })

let variants ~base lines =
  let sounds =
    List.filter_map
      (fun line ->
        Option.bind (after ~prefix:"#EXT-X-MEDIA:" line) (fun text ->
            let found = attributes text in
            match
              ( List.assoc_opt "TYPE" found,
                List.assoc_opt "GROUP-ID" found,
                List.assoc_opt "URI" found )
            with
            | Some "AUDIO", Some group, Some uri ->
                let first =
                  Option.equal String.equal
                    (List.assoc_opt "DEFAULT" found)
                    (Some "YES")
                in
                Some (group, Address.resolve ~base uri, first)
            | _, _, _ -> None))
      lines
  in
  (* A group none of whose sound has an address has it with the picture. *)
  let sound group =
    let of_group =
      List.filter (fun (name, _, _) -> String.equal name group) sounds
    in
    let first = List.find_opt (fun (_, _, first) -> first) of_group in
    match (first, of_group) with
    | Some (_, uri, _), _ | None, (_, uri, _) :: _ -> Some uri
    | None, [] -> None
  in
  let height text =
    match String.split_on_char 'x' (String.lowercase_ascii text) with
    | [ _; height ] -> natural height
    | _ -> None
  in
  let rec go found = function
    | [] -> List.rev found
    | line :: rest -> (
        match after ~prefix:"#EXT-X-STREAM-INF:" line with
        | None -> go found rest
        | Some text -> (
            let said = attributes text in
            match
              List.find_opt
                (fun line -> not (String.starts_with ~prefix:"#" line))
                rest
            with
            | None -> List.rev found
            | Some uri ->
                let variant : variant =
                  {
                    address = Address.resolve ~base uri;
                    bandwidth =
                      Option.value ~default:0
                        (Option.bind (List.assoc_opt "BANDWIDTH" said) natural);
                    height =
                      Option.bind (List.assoc_opt "RESOLUTION" said) height;
                    sound = Option.bind (List.assoc_opt "AUDIO" said) sound;
                  }
                in
                go (variant :: found) rest))
  in
  go [] lines

let parse ~base text =
  let lines =
    List.filter_map
      (fun line -> match String.trim line with "" -> None | line -> Some line)
      (String.split_on_char '\n' text)
  in
  match lines with
  | first :: lines
    when String.ends_with ~suffix:"#EXTM3U" first
         || String.starts_with ~prefix:"#EXTM3U" first -> (
      match variants ~base lines with
      | [] -> media ~base lines
      | variants -> Ok (Variants variants))
  | _ :: _ | [] -> Error (`Hls `Not_a_playlist)

let best ~height:most variants =
  let order (a : variant) (b : variant) =
    match
      Int.compare
        (Option.value a.height ~default:0)
        (Option.value b.height ~default:0)
    with
    | 0 -> Int.compare a.bandwidth b.bandwidth
    | order -> order
  in
  let fits (v : variant) =
    Option.fold ~none:true ~some:(fun h -> h <= most) v.height
  in
  let sorted = List.sort order variants in
  match List.rev (List.filter fits sorted) with
  | finest :: _ -> Some finest
  | [] -> List.find_opt (fun _ -> true) sorted

let live_lead = 3

let next ~after (media : media) =
  let at_first () =
    if media.ended then media.segments
    else
      let n = List.length media.segments in
      List.filteri (fun i _ -> i >= n - live_lead) media.segments
  in
  match after with
  | None -> at_first ()
  | Some after ->
      let last =
        List.fold_left
          (fun last (s : segment) -> Int.max last s.number)
          (-1) media.segments
      in
      (* Beyond what a late playlist would explain, its server began again. *)
      if last >= 0 && last + List.length media.segments < after then at_first ()
      else List.filter (fun (s : segment) -> s.number > after) media.segments
