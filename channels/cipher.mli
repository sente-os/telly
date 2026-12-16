(** What a segment is enciphered with, taken off as it comes: AES-128 in cipher
    block chaining, its end padded, as RFC 8216's section 5.2 has it. *)

type t

val create : key:string -> vector:string -> t option
(** [None] unless each is of sixteen bytes. *)

val add : t -> string -> string
(** What can be read once so much more has come. *)

val finish : t -> string
(** The last of it, without its padding. Cut short or padded wrongly, all that
    {!add} gave is whole and this is empty. *)
