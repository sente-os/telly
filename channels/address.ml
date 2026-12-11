let starts text prefix =
  String.starts_with ~prefix (String.lowercase_ascii text)

let is_web text = starts text "http://" || starts text "https://"

let cut text c =
  match String.index_opt text c with
  | None -> (text, "")
  | Some at ->
      (String.sub text 0 at, String.sub text at (String.length text - at))

(* The scheme with its colon, the host with its slashes, the path, and what
   is asked. *)
let parts address =
  let address, _fragment = cut address '#' in
  match String.index_opt address ':' with
  | None -> ("", "", address, "")
  | Some at ->
      let scheme = String.sub address 0 (at + 1) in
      let rest = String.sub address (at + 1) (String.length address - at - 1) in
      let before, asked = cut rest '?' in
      if String.starts_with ~prefix:"//" before then
        let host, path =
          cut (String.sub before 2 (String.length before - 2)) '/'
        in
        (scheme, "//" ^ host, path, asked)
      else (scheme, "", before, asked)

(* A path without its "." and "..", RFC 3986's section 5.2.4. *)
let tidy path =
  let rec go kept = function
    | [] -> List.rev kept
    | [ "." ] -> List.rev ("" :: kept)
    | [ ".." ] -> List.rev ("" :: up kept)
    | "." :: rest -> go kept rest
    | ".." :: rest -> go (up kept) rest
    | part :: rest -> go (part :: kept) rest
  and up = function [] | [ "" ] -> [ "" ] | _ :: kept -> kept in
  String.concat "/" (go [] (String.split_on_char '/' path))

let has_scheme reference =
  match String.index_opt reference ':' with
  | None | Some 0 -> false
  | Some at ->
      String.for_all
        (function
          | 'a' .. 'z' | 'A' .. 'Z' | '0' .. '9' | '+' | '-' | '.' -> true
          | _ -> false)
        (String.sub reference 0 at)

let resolve ~base reference =
  let scheme, host, path, asked = parts base in
  if has_scheme reference then reference
  else if String.starts_with ~prefix:"//" reference then scheme ^ reference
  else
    let origin = scheme ^ host in
    let target, query = cut (fst (cut reference '#')) '?' in
    if String.equal target "" then
      origin ^ path ^ if String.equal query "" then asked else query
    else if String.starts_with ~prefix:"/" target then
      origin ^ tidy target ^ query
    else
      let folder =
        match String.rindex_opt path '/' with
        | Some at -> String.sub path 0 (at + 1)
        | None -> "/"
      in
      origin ^ tidy (folder ^ target) ^ query
