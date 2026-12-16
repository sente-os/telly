(** A connection to who broadcasts, with the cookies it is given. *)

type t
type error = [ `Line of string ]

val error_to_string : error -> string

val create :
  Guitype_web.t ->
  now:(unit -> Ptime.t) ->
  ?user_agent:string ->
  ?referrer:string ->
  unit ->
  t

type document = {
  body : string;
  address : string;  (** Where it was in the end. *)
}

val get : t -> string -> (document, [> error ]) result

type found =
  | Playlist of document
  | Endless of string
      (** What is not a playlist is the broadcast itself, at that address. *)

val look : t -> string -> (found, [> error ]) result

val fetch :
  t ->
  Feed.t ->
  ?part:Channels.Hls.bytes ->
  ?cipher:string * string ->
  string ->
  (unit, [> error ]) result
(** Into the feed as it comes, deciphered by AES-128 with a key and the bytes it
    starts from. It waits while the feed has enough. Cancelled, it stops the
    feed. *)
