type channel = {
  name : string;
  address : string;
  group : string;
  logo : string option;
  user_agent : string option;
  referrer : string option;
  id : string option;
  country : string option;
}

(* What lines before an address have said of it. *)
type said = {
  name : string;
  group : string;
  logo : string option;
  user_agent : string option;
  referrer : string option;
  id : string option;
  country : string option;
}

let nothing =
  {
    name = "";
    group = "";
    logo = None;
    user_agent = None;
    referrer = None;
    id = None;
    country = None;
  }

let known text = if String.equal text "" then None else Some text

let after ~prefix text =
  if
    String.starts_with
      ~prefix:(String.lowercase_ascii prefix)
      (String.lowercase_ascii text)
  then
    let n = String.length prefix in
    Some (String.trim (String.sub text n (String.length text - n)))
  else None

(* The attributes of an #EXTINF line, their names in small letters, and the
   name after the comma that no quotation marks hold. *)
let attributes line =
  let length = String.length line in
  let b = Buffer.create 64 in
  let taken () =
    let text = Buffer.contents b in
    Buffer.clear b;
    text
  in
  let rec plain found at =
    if at >= length then (List.rev found, "")
    else
      match line.[at] with
      | ',' -> (List.rev found, String.sub line (at + 1) (length - at - 1))
      | ' ' | '\t' ->
          Buffer.clear b;
          plain found (at + 1)
      | '=' when at + 1 < length && line.[at + 1] = '"' ->
          quoted found (String.lowercase_ascii (taken ())) (at + 2)
      | c ->
          Buffer.add_char b c;
          plain found (at + 1)
  and quoted found name at =
    if at >= length then (List.rev found, "")
    else
      match line.[at] with
      | '"' ->
          let value = String.trim (taken ()) in
          plain ((name, value) :: found) (at + 1)
      | c ->
          Buffer.add_char b c;
          quoted found name (at + 1)
  in
  plain [] 0

let first_group text =
  match String.split_on_char ';' text with
  | first :: _ -> String.trim first
  | [] -> ""

let information said line =
  let found, name = attributes line in
  let get name = Option.bind (List.assoc_opt name found) known in
  let name =
    match (String.trim name, get "tvg-name") with
    | "", Some name -> name
    | name, _ -> name
  in
  {
    name;
    group = Option.fold ~none:said.group ~some:first_group (get "group-title");
    logo =
      Option.bind (get "tvg-logo") (fun logo ->
          if Address.is_web logo then Some logo else None);
    user_agent =
      (match get "user-agent" with
      | Some _ as agent -> agent
      | None -> said.user_agent);
    referrer =
      (match get "referrer" with
      | Some _ as referrer -> referrer
      | None -> said.referrer);
    id = get "tvg-id";
    country = get "tvg-country";
  }

let option said text =
  match String.index_opt text '=' with
  | None -> said
  | Some at -> (
      let value =
        known (String.sub text (at + 1) (String.length text - at - 1))
      in
      match String.lowercase_ascii (String.sub text 0 at) with
      | "http-user-agent" | "user-agent" -> { said with user_agent = value }
      | "http-referrer" | "http-referer" | "referer" | "referrer" ->
          { said with referrer = value }
      | _ -> said)

(* Kodi's way: options after the address, past a "|". *)
let split_address said line =
  match String.index_opt line '|' with
  | None -> (line, said)
  | Some at ->
      ( String.sub line 0 at,
        List.fold_left option said
          (String.split_on_char '&'
             (String.sub line (at + 1) (String.length line - at - 1))) )

let host address =
  match String.split_on_char '/' address with
  | _scheme :: "" :: host :: _ -> String.lowercase_ascii host
  | _ -> ""

let is_page address =
  let host = host address in
  List.exists
    (fun site ->
      String.equal host site || String.ends_with ~suffix:("." ^ site) host)
    [ "youtube.com"; "youtu.be"; "twitch.tv"; "dailymotion.com" ]

let channel said line =
  let address, said = split_address said line in
  let address = String.trim address in
  if (not (Address.is_web address)) || is_page address then None
  else
    let name = if String.equal said.name "" then host address else said.name in
    Some
      ({
         name;
         address;
         group = said.group;
         logo = said.logo;
         user_agent = said.user_agent;
         referrer = said.referrer;
         id = said.id;
         country = said.country;
       }
        : channel)

let parse text =
  let text =
    if String.starts_with ~prefix:"\xef\xbb\xbf" text then
      String.sub text 3 (String.length text - 3)
    else text
  in
  let line (said, found) line =
    let line = String.trim line in
    if String.equal line "" then (said, found)
    else
      match after ~prefix:"#EXTINF:" line with
      | Some rest -> (information said rest, found)
      | None -> (
          match after ~prefix:"#EXTGRP:" line with
          | Some group -> ({ said with group = first_group group }, found)
          | None -> (
              match after ~prefix:"#EXTVLCOPT:" line with
              | Some rest -> (option said rest, found)
              | None -> (
                  if line.[0] = '#' then (said, found)
                  else
                    ( nothing,
                      match channel said line with
                      | Some channel -> channel :: found
                      | None -> found ))))
  in
  let _said, found =
    List.fold_left line (nothing, []) (String.split_on_char '\n' text)
  in
  List.rev found

let country (c : channel) =
  match Option.bind c.id Names.country with
  | Some _ as country -> country
  | None ->
      Option.bind c.country (fun said ->
          match String.lowercase_ascii said with
          | "gb" -> Some "uk"
          | code when String.length code = 2 -> Some code
          | _ -> None)

let schedules text =
  let line =
    match String.index_opt text '\n' with
    | Some at -> String.sub text 0 at
    | None -> text
  in
  let found, _name = attributes (line ^ " ") in
  List.concat_map
    (fun (name, value) ->
      match name with
      | "x-tvg-url" | "url-tvg" | "tvg-url" ->
          List.filter Address.is_web
            (List.map String.trim (String.split_on_char ',' value))
      | _ -> [])
    found

let groups channels =
  let counts = Hashtbl.create 64 in
  let order =
    List.fold_left
      (fun order (c : channel) ->
        match Hashtbl.find_opt counts c.group with
        | Some n ->
            Hashtbl.replace counts c.group (n + 1);
            order
        | None ->
            Hashtbl.replace counts c.group 1;
            c.group :: order)
      [] channels
  in
  List.rev_map
    (fun group ->
      (group, Option.value (Hashtbl.find_opt counts group) ~default:0))
    order

let contains ~sub text =
  let n = String.length sub and m = String.length text in
  let rec from i =
    i + n <= m && (String.equal (String.sub text i n) sub || from (i + 1))
  in
  from 0

let search words channels =
  match
    List.filter
      (fun word -> not (String.equal word ""))
      (String.split_on_char ' ' (String.lowercase_ascii words))
  with
  | [] -> channels
  | words ->
      List.filter
        (fun (c : channel) ->
          let name = String.lowercase_ascii c.name in
          List.for_all (fun sub -> contains ~sub name) words)
        channels
