type program = {
  start : Ptime.t;
  stop : Ptime.t;
  title : string;
  description : string;
}

module By_address = Map.Make (String)

type t = program array By_address.t

let empty = By_address.empty
let add a b = By_address.union (fun _address _a b -> Some b) a b

let programs t (c : Playlist.channel) =
  Option.value (By_address.find_opt c.address t) ~default:[||]

let at t c now =
  Array.find_opt
    (fun p ->
      (not (Ptime.is_later p.start ~than:now))
      && Ptime.is_later p.stop ~than:now)
    (programs t c)

let after t c now =
  Array.find_opt (fun p -> Ptime.is_later p.start ~than:now) (programs t c)

(* Reading. *)

let find ~sub text from =
  let n = String.length sub and length = String.length text in
  let rec go at =
    if at + n > length then None
    else
      match String.index_from_opt text at sub.[0] with
      | None -> None
      | Some at when at + n > length -> None
      | Some at ->
          let rec same i = i = n || (text.[at + i] = sub.[i] && same (i + 1)) in
          if same 1 then Some at else go (at + 1)
  in
  if from > length then None else go from

let entity name =
  let number text =
    match int_of_string_opt text with
    | Some code when Uchar.is_valid code ->
        let b = Buffer.create 4 in
        Buffer.add_utf_8_uchar b (Uchar.of_int code);
        Some (Buffer.contents b)
    | Some _ | None -> None
  in
  match name with
  | "amp" -> Some "&"
  | "lt" -> Some "<"
  | "gt" -> Some ">"
  | "quot" -> Some "\""
  | "apos" -> Some "'"
  | "nbsp" -> Some " "
  | _ ->
      let tail n = String.sub name n (String.length name - n) in
      if String.starts_with ~prefix:"#x" name then number ("0x" ^ tail 2)
      else if String.starts_with ~prefix:"#" name then number (tail 1)
      else None

let longest_entity = 8

let unescape text =
  if not (String.contains text '&') then text
  else
    let b = Buffer.create (String.length text) in
    let rec go at =
      match String.index_from_opt text at '&' with
      | None -> Buffer.add_substring b text at (String.length text - at)
      | Some amp -> (
          Buffer.add_substring b text at (amp - at);
          let known =
            Option.bind (String.index_from_opt text amp ';') (fun semi ->
                if semi - amp > longest_entity then None
                else
                  Option.map
                    (fun said -> (said, semi + 1))
                    (entity (String.sub text (amp + 1) (semi - amp - 1))))
          in
          match known with
          | Some (said, next) ->
              Buffer.add_string b said;
              go next
          | None ->
              Buffer.add_char b '&';
              go (amp + 1))
    in
    go 0;
    Buffer.contents b

let attribute element name =
  let quoted quote =
    let opening = Printf.sprintf " %s=%c" name quote in
    Option.bind (find ~sub:opening element 0) (fun at ->
        let from = at + String.length opening in
        Option.map
          (fun ends -> unescape (String.sub element from (ends - from)))
          (String.index_from_opt element from quote))
  in
  match quoted '"' with Some _ as found -> found | None -> quoted '\''

let plain text =
  let text = String.trim text in
  let opening = "<![CDATA[" and closing = "]]>" in
  if
    String.starts_with ~prefix:opening text
    && String.ends_with ~suffix:closing text
  then
    let from = String.length opening in
    String.sub text from (String.length text - from - String.length closing)
  else unescape text

(* What each of an element's children of that name holds, and where the last
   ends. *)
let children element name =
  let opening = "<" ^ name and closing = "</" ^ name ^ ">" in
  let rec go found from =
    match find ~sub:opening element from with
    | None -> List.rev found
    | Some at -> (
        match String.index_from_opt element at '>' with
        | None -> List.rev found
        | Some ends -> (
            match find ~sub:closing element ends with
            | None -> List.rev found
            | Some until ->
                go
                  (plain (String.sub element (ends + 1) (until - ends - 1))
                  :: found)
                  (until + String.length closing)))
  in
  go [] 0

let child element name =
  match children element name with first :: _ -> first | [] -> ""

(* 20261211180000 +0200, its seconds and zone sometimes left out. *)
let time text =
  let text = String.trim text in
  let digits, zone =
    match String.index_opt text ' ' with
    | Some at ->
        ( String.sub text 0 at,
          String.trim (String.sub text at (String.length text - at)) )
    | None -> (text, "")
  in
  let number text from count =
    if
      from + count <= String.length text
      && String.for_all
           (function '0' .. '9' -> true | _ -> false)
           (String.sub text from count)
    then int_of_string_opt ("0u" ^ String.sub text from count)
    else None
  in
  let offset =
    match (zone, number zone 1 2, number zone 3 2) with
    | "", _, _ -> 0
    | _, Some hours, Some minutes ->
        let seconds = ((hours * 60) + minutes) * 60 in
        if zone.[0] = '-' then -seconds else seconds
    | _, _, _ -> 0
  in
  match (number digits 0 4, number digits 4 2, number digits 6 2) with
  | Some year, Some month, Some day ->
      let part from = Option.value (number digits from 2) ~default:0 in
      Ptime.of_date_time
        ((year, month, day), ((part 8, part 10, part 12), offset))
  | _, _, _ -> None

type entry = { id : string; keys : string list }

type reader = {
  channels : Playlist.channel list;
  from : Ptime.t;
  until : Ptime.t;
  mutable pending : string; (* what is not read yet *)
  mutable entries : entry list;
  mutable followed : (string, string list) Hashtbl.t option;
      (* the addresses an identifier's programs are for *)
  found : (string, program list) Hashtbl.t;
}

let reader ~channels ~from ~until =
  {
    channels;
    from;
    until;
    pending = "";
    entries = [];
    followed = None;
    found = Hashtbl.create 64;
  }

let same_country a b =
  match (a, b) with
  | Some a, Some b -> String.equal a b
  | (Some _ | None), _ -> true

(* For each channel, the identifier that is its own, or else the first that is
   called what it is. *)
let follow t =
  let entries = List.rev t.entries in
  let ids = Hashtbl.create 1024 and called = Hashtbl.create 1024 in
  List.iter
    (fun { id; keys } ->
      Hashtbl.replace ids id ();
      List.iter (fun key -> Hashtbl.add called key id) (List.rev keys))
    (List.rev entries);
  let followed = Hashtbl.create 64 in
  List.iter
    (fun (c : Playlist.channel) ->
      let country = Playlist.country c in
      let named key =
        if String.equal key "" then None
        else
          List.find_opt
            (fun id -> same_country country (Names.country id))
            (Hashtbl.find_all called key)
      in
      let id =
        match c.id with
        | Some id when Hashtbl.mem ids id -> Some id
        | Some id -> (
            match named (Names.id_key id) with
            | Some _ as id -> id
            | None -> named (Names.key c.name))
        | None -> named (Names.key c.name)
      in
      Option.iter
        (fun id ->
          let others =
            Option.value (Hashtbl.find_opt followed id) ~default:[]
          in
          Hashtbl.replace followed id (c.address :: others))
        id)
    t.channels;
  t.followed <- Some followed;
  followed

let channel t element =
  match attribute element "id" with
  (* Hours later than the channel of that name. *)
  | Some id when Option.is_some (find ~sub:"(+" id 0) -> ()
  | Some id ->
      let keys =
        Names.id_key id :: List.map Names.key (children element "display-name")
      in
      t.entries <- { id; keys } :: t.entries
  | None -> ()

(* An hour, of one whose end is not said. *)
let usual = Ptime.Span.of_int_s 3600

let program t element =
  let followed =
    match t.followed with Some followed -> followed | None -> follow t
  in
  match
    Option.bind (attribute element "channel") (Hashtbl.find_opt followed)
  with
  | None -> ()
  | Some addresses -> (
      match Option.bind (attribute element "start") time with
      | None -> ()
      | Some start -> (
          let stop =
            match Option.bind (attribute element "stop") time with
            | Some _ as stop -> stop
            | None -> Ptime.add_span start usual
          in
          match stop with
          | Some stop
            when Ptime.is_later stop ~than:t.from
                 && Ptime.is_earlier start ~than:t.until
                 && Ptime.is_later stop ~than:start ->
              let program =
                {
                  start;
                  stop;
                  title = child element "title";
                  description = child element "desc";
                }
              in
              List.iter
                (fun address ->
                  let others =
                    Option.value (Hashtbl.find_opt t.found address) ~default:[]
                  in
                  Hashtbl.replace t.found address (program :: others))
                addresses
          | Some _ | None -> ()))

let longest = 1_000_000

let feed t chunk =
  let text = t.pending ^ chunk in
  let length = String.length text in
  let is name at =
    let n = String.length name in
    at + n < length
    && String.equal (String.sub text at n) name
    && match text.[at + n] with ' ' | '\t' | '\r' | '\n' -> true | _ -> false
  in
  let rec go at =
    match String.index_from_opt text at '<' with
    | None -> length
    | Some at ->
        if is "<programme" at then element at "</programme>" program
        else if is "<channel" at then element at "</channel>" channel
        else if length - at <= String.length "<programme" then at
        else go (at + 1)
  and element at closing read =
    match find ~sub:closing text at with
    | None -> at
    | Some ends ->
        let next = ends + String.length closing in
        read t (String.sub text at (next - at));
        go next
  in
  let read = go 0 in
  t.pending <-
    (if length - read > longest then "" else String.sub text read (length - read))

let finish t =
  Hashtbl.fold
    (fun address found programs ->
      let sorted = List.sort (fun a b -> Ptime.compare a.start b.start) found in
      (* Two sources in one file say the same twice. *)
      let once =
        List.fold_left
          (fun kept p ->
            match kept with
            | last :: _ when Ptime.is_earlier p.start ~than:last.stop -> kept
            | _ :: _ | [] -> p :: kept)
          [] sorted
      in
      By_address.add address (Array.of_list (List.rev once)) programs)
    t.found empty

(* Which to read. *)

let few = 4

let file_country address =
  match String.split_on_char '.' (Filename.basename address) with
  | [] -> None
  | name :: _ -> (
      let last =
        match List.rev (String.split_on_char '_' name) with
        | last :: _ -> last
        | [] -> name
      in
      match String.length last with
      | (2 | 3)
        when (match last.[0] with 'A' .. 'Z' -> true | _ -> false)
             && match last.[1] with 'A' .. 'Z' -> true | _ -> false ->
          if
            String.length last = 2
            || match last.[2] with '0' .. '9' -> true | _ -> false
          then Some (String.lowercase_ascii (String.sub last 0 2))
          else None
      | _ -> None)

let wanted addresses channels =
  if List.compare_length_with addresses few <= 0 then addresses
  else
    let countries = List.filter_map Playlist.country channels in
    List.filter
      (fun address ->
        match file_country address with
        | Some country -> List.mem country countries
        | None -> false)
      addresses
