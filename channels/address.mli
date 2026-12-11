(** Addresses of what is on the network. *)

val is_web : string -> bool
(** Whether it begins as an [http] or [https] address does. *)

val resolve : base:string -> string -> string
(** What a reference in the document at [base] means, as RFC 3986 has it. *)
