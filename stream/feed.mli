(** A broadcast as it comes, bytes put in by a {!Line} and read by a {!Player}.
*)

type t

val with_ : (t -> 'a) -> 'a
(** Stopped at the end. *)

val finish : t -> unit
(** There is no more. *)

val stop : t -> unit
(** Nothing more of it is wanted. *)
