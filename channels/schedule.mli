(** What is on and when, as an XMLTV file says. *)

type program = {
  start : Ptime.t;
  stop : Ptime.t;
  title : string;
  description : string;  (** [""] when it has none. *)
}

type t
(** One address's programs each, in their order. *)

val empty : t

val add : t -> t -> t
(** Both; a channel in both has the second's programs. *)

val programs : t -> Playlist.channel -> program array

val at : t -> Playlist.channel -> Ptime.t -> program option
(** What is on then. *)

val after : t -> Playlist.channel -> Ptime.t -> program option
(** What begins next. *)

(** {1 Reading} *)

type reader

val reader :
  channels:Playlist.channel list -> from:Ptime.t -> until:Ptime.t -> reader
(** Of those channels alone, and what is on in that time alone. *)

val feed : reader -> string -> unit
(** The file's next bytes, broken anywhere. *)

val finish : reader -> t

(** {1 Which to read} *)

val wanted : string list -> Playlist.channel list -> string list
(** Of the addresses of schedules, those that may have the channels. A long list
    has one a country, named for it, as [epg_ripper_UK1.xml.gz]. *)
