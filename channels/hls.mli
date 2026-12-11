(** HTTP Live Streaming's playlists, RFC 8216: what there is of a broadcast, and
    where. *)

type bytes = { first : int; length : int }
(** A part of a file. *)

type key = { address : string; vector : string }
(** What a segment is enciphered with, by AES-128: where its key is, and the
    sixteen bytes it starts from. *)

type segment = {
  number : int;  (** Of all the broadcast's, however few are listed. *)
  address : string;
  part : bytes option;
  duration : Mtime.Span.t;
  key : key option;
  start : (string * bytes option) option;
      (** What comes before the first of those that share it. *)
  cut : bool;  (** It does not go on from the one before. *)
}

type media = {
  segments : segment list;
  longest : Mtime.Span.t;  (** No segment is longer. *)
  ended : bool;  (** There will be no more. *)
}

type variant = {
  address : string;
  bandwidth : int;  (** In bits a second. *)
  height : int option;  (** Of its picture, in pixels. *)
  sound : string option;  (** Where its sound is, when it is apart. *)
}

type t = Variants of variant list | Media of media
type error = [ `Hls of [ `Not_a_playlist | `Protected ] ]

val error_to_string : error -> string

val parse : base:string -> string -> (t, [> error ]) result
(** A playlist that was at [base]. [`Protected] is one whose key only a licensed
    player is given. *)

val best : height:int -> variant list -> variant option
(** The finest no higher than that, or else the lowest there is. *)

val next : after:int option -> media -> segment list
(** The segments after the one of that number. At first, of a broadcast the last
    three, as RFC 8216's section 6.3.3 has it, and of what has ended all; of one
    that began again, as at first. *)
