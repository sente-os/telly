(* Telly's own log source, on which the program writes what went wrong. *)

let src = Logs.Src.create "telly" ~doc:"Telly, live television"

include (val Logs.src_log src : Logs.LOG)

(* Where an address is: a file's path whole, and of one on the web its host
   alone, since the rest of it, a path or a query, may hold a subscriber's
   name or key. *)
let place address =
  let sub s from = String.sub s from (String.length s - from) in
  let scheme = "://" in
  let rec find i =
    if i + 3 > String.length address then None
    else if String.equal (String.sub address i 3) scheme then Some (i + 3)
    else find (i + 1)
  in
  match find 0 with
  | None -> address
  | Some from -> (
      let rest = sub address from in
      let authority =
        match String.index_from_opt rest 0 '/' with
        | Some i -> String.sub rest 0 i
        | None -> (
            match String.index_opt rest '?' with
            | Some i -> String.sub rest 0 i
            | None -> rest)
      in
      match String.rindex_opt authority '@' with
      | Some i -> sub authority (i + 1)
      | None -> authority)
