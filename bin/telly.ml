(* The program: television, on this computer. *)

open Guitype
module Player = Stream.Player
module Tuner = Stream.Tuner

let signature = "application/x-vnd.sente-telly"

let about =
  {
    App.name = "Telly";
    version = Version.number;
    description = "Live television over the internet.";
    maker = "Sente";
    since = 2026;
  }

let zone () = Option.value (Ptime_clock.current_tz_offset_s ()) ~default:0

let system_folder which =
  match Files.folder which with
  | Ok path -> path
  | Error e ->
      prerr_endline (Files.error_to_string e);
      exit 1

let () =
  Log.setup ();
  Eio_main.run @@ fun env ->
  Eio.Switch.run @@ fun sw ->
  let mono_clock = Eio.Stdenv.mono_clock env and now = Ptime_clock.now in
  let web =
    Guitype_web.create ~sw ~net:(Eio.Stdenv.net env) ~mono_clock ~about
  in
  App.main ~id:signature ~about (fun () ->
      let settings = system_folder Settings and cache = system_folder Cache in
      let player = Player.create () in
      App.fork (fun () -> Player.run player);
      Telly_screens.Main_window.make
        ~player:
          {
            watch = Tuner.watch player ~web ~now ~mono_clock;
            stop = (fun () -> Player.stop player);
            set_volume = Player.set_volume player;
            await = (fun () -> Player.await player);
          }
        ~download:(fun ?timeout ~url path ->
          Guitype_web.download web ?timeout ~url path)
        ~now ~zone ~mono_clock
        ~domains:(Eio.Stdenv.domain_mgr env)
        ~settings ~cache ())
