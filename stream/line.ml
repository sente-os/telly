module Cipher = Channels.Cipher
module Client = Spindle_client
module Hls = Channels.Hls

type t = {
  client : Client.t;
  cookies : Client.Cookies.t;
  headers : (string * string) list;
}

type error = [ `Line of string ]

let error_to_string (`Line why) = why
let ( let* ) = Result.bind

(* Many servers refuse a player they do not know the kind of. *)
let agent = "Mozilla/5.0 (compatible; Telly)"

let create web ~now ?(user_agent = agent) ?referrer () =
  {
    client = Guitype_web.client web;
    cookies = Client.Cookies.create ~now ();
    headers =
      ("User-Agent", user_agent)
      :: Option.fold ~none:[] ~some:(fun r -> [ ("Referer", r) ]) referrer;
  }

let refused = function
  | 401 | 403 | 451 ->
      "Its server does not show it to you, perhaps for the country you are in."
  | 404 | 410 -> "It is no longer where the list says."
  | status -> Printf.sprintf "Its server answered with an error, %d." status

let why = function
  | `Line why -> why
  | `Unsent (`Lookup, _) | `Lost (`Lookup, _) ->
      "Its server could not be found."
  | `Unsent ((`Connect | `Timeout), _) | `Lost ((`Connect | `Timeout), _) ->
      "Its server does not answer."
  | `Unsent (`Certificate, _) | `Lost (`Certificate, _) ->
      "Its server's certificate is not valid."
  | #Client.error as e -> Client.error_to_string e ^ "."

(* A lookup fails often in a VM. *)
let tries = 3

(* What [read] makes of the answer. *)
let ask t ?(headers = []) ?decompress address read =
  let address, asked = Guitype_web.request address in
  let rec go tried =
    match
      Result.join
        (Client.stream t.client
           ~connect_timeout:Mtime.Span.(12 * s)
           ~timeout:Mtime.Span.(27 * s)
           ~read_timeout:Mtime.Span.(15 * s)
           ?decompress ~cookies:t.cookies
           ~headers:(asked @ headers @ t.headers)
           `GET address
           (fun (answer : Client.Body.t Client.response) ->
             match Spindle_http.Status.to_int answer.status with
             | status when status >= 400 -> Error (`Line (refused status))
             | _ -> read answer))
    with
    | Error (`Unsent ((`Lookup | `Connect), _)) when tried < tries ->
        go (tried + 1)
    | (Ok _ | Error _) as ended -> ended
  in
  Result.map_error (fun e -> `Line (why e)) (go 1)

type document = { body : string; address : string }

let most = 32 * 1024 * 1024

(* Until [enough] of what has come, or its end. *)
let whole (answer : Client.Body.t Client.response) ~enough =
  let body = Buffer.create 65536 in
  let rec go () =
    let* more = Client.Body.read answer.body in
    match more with
    | `End -> Ok (Buffer.contents body)
    | `Data data ->
        Buffer.add_string body data;
        if enough body then Ok (Buffer.contents body)
        else if Buffer.length body > most then
          Error (`Line "Its server sends too much.")
        else go ()
  in
  Result.map (fun body -> { body; address = answer.url }) (go ())

let get t address =
  ask t ~decompress:true address (whole ~enough:(fun _ -> false))

type found = Playlist of document | Endless of string

(* A playlist begins with its mark, or with the mark of its encoding and then
   that. What has no such start is left there, as it may have no end. *)
let mark = "#EXTM3U"

let endless start =
  let rec marked at =
    at <= 8
    && at + String.length mark <= String.length start
    && (String.equal (String.sub start at (String.length mark)) mark
       || marked (at + 1))
  in
  String.length start >= 16 && not (marked 0)

let look t address =
  ask t ~decompress:true address @@ fun answer ->
  let* found =
    whole answer ~enough:(fun body ->
        endless (Buffer.sub body 0 (Int.min 16 (Buffer.length body))))
  in
  if endless found.body then Ok (Endless found.address) else Ok (Playlist found)

let into feed ~cipher (answer : Client.Body.t Client.response) =
  let put data =
    if String.equal data "" || Feed.append feed data then Ok ()
    else Error (`Line "It was stopped.")
  in
  let rec go () =
    let* more = Client.Body.read answer.body in
    match (more, cipher) with
    | `End, None -> Ok ()
    | `End, Some cipher -> put (Cipher.finish cipher)
    | `Data data, None -> go_on data
    | `Data data, Some cipher -> go_on (Cipher.add cipher data)
  and go_on data =
    let* () = put data in
    go ()
  in
  go ()

let fetch t feed ?part ?cipher address =
  let headers =
    match part with
    | Some { Hls.first; length } ->
        [ ("Range", Printf.sprintf "bytes=%d-%d" first (first + length - 1)) ]
    | None -> []
  in
  (* Anew at each try. *)
  let cipher () =
    match cipher with
    | None -> Ok None
    | Some (key, vector) -> (
        match Cipher.create ~key ~vector with
        | Some cipher -> Ok (Some cipher)
        | None -> Error (`Line "Its key is not one."))
  in
  ask t ~headers address @@ fun answer ->
  let* cipher = cipher () in
  Feed.filling feed (fun () -> into feed ~cipher answer)
