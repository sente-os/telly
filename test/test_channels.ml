module Address = Channels.Address
module Playlist = Channels.Playlist
module Hls = Channels.Hls
module Schedule = Channels.Schedule

let check_text = Alcotest.(check string)
let check_int = Alcotest.(check int)
let check_texts = Alcotest.(check (list string))

let addresses () =
  let base = "https://tv.example/a/b/list.m3u8?token=1" in
  List.iter
    (fun (reference, expected) ->
      check_text reference expected (Address.resolve ~base reference))
    [
      ("seg.ts", "https://tv.example/a/b/seg.ts");
      ("../seg.ts?x=1", "https://tv.example/a/seg.ts?x=1");
      ("/seg.ts", "https://tv.example/seg.ts");
      ("//cdn.example/seg.ts", "https://cdn.example/seg.ts");
      ("http://other.example/s.ts", "http://other.example/s.ts");
      ("?t=2", "https://tv.example/a/b/list.m3u8?t=2");
      ("../../../up.ts", "https://tv.example/up.ts");
      ("a/./c.ts?u=http://x/y", "https://tv.example/a/b/a/c.ts?u=http://x/y");
    ];
  check_text "a host alone" "http://tv.example/x.ts"
    (Address.resolve ~base:"http://tv.example" "x.ts")

let list =
  "\xef\xbb\xbf#EXTM3U x-tvg-url=\"http://epg\"\r\n\
   #EXTINF:-1 tvg-id=\"a\" tvg-logo=\"https://l/a.png\" group-title=\"News, \
   World;Other\",Channel A, the first\r\n\
   #EXTVLCOPT:http-user-agent=Agent=1\r\n\
   https://tv/a.m3u8\r\n\
   \r\n\
   #EXTINF:-1 tvg-name=\"Bee\",\r\n\
   #EXTGRP:Sport\r\n\
   http://tv/b.ts|User-Agent=X&Referer=http://r/\r\n\
   #EXTINF:-1,Tube\r\n\
   https://www.youtube.com/watch?v=1\r\n\
   #EXTINF:-1,Local\r\n\
   file:///etc/passwd\r\n\
   https://bare.example/live.m3u8"

let playlists () =
  let channels = Playlist.parse list in
  check_texts "names"
    [ "Channel A, the first"; "Bee"; "bare.example" ]
    (List.map (fun (c : Playlist.channel) -> c.name) channels);
  check_texts "groups"
    [ "News, World"; "Sport"; "" ]
    (List.map fst (Playlist.groups channels));
  check_texts "addresses"
    [ "https://tv/a.m3u8"; "http://tv/b.ts"; "https://bare.example/live.m3u8" ]
    (List.map (fun (c : Playlist.channel) -> c.address) channels);
  check_texts "agents" [ "Agent=1"; "X"; "" ]
    (List.map
       (fun (c : Playlist.channel) -> Option.value c.user_agent ~default:"")
       channels);
  check_texts "found" [ "Channel A, the first" ]
    (List.map
       (fun (c : Playlist.channel) -> c.name)
       (Playlist.search " FIRST chan " channels));
  check_int "of none" 0 (List.length (Playlist.parse ""))

let media ~base text =
  match Hls.parse ~base text with
  | Ok (Media media) -> media
  | Ok (Variants _) -> Alcotest.fail "variants"
  | Error (`Hls _ as e) -> Alcotest.fail (Hls.error_to_string e)

let live first count =
  Printf.sprintf
    "#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXT-X-MEDIA-SEQUENCE:%d\n%s" first
    (String.concat ""
       (List.init count (fun i ->
            Printf.sprintf "#EXTINF:6.0,\ns%d.ts\n" (first + i))))

let numbers segments = List.map (fun (s : Hls.segment) -> s.number) segments
let check_ints = Alcotest.(check (list int))

let broadcasts () =
  let at first count = media ~base:"http://tv/l.m3u8" (live first count) in
  check_ints "the last three" [ 13; 14; 15 ]
    (numbers (Hls.next ~after:None (at 10 6)));
  check_ints "those after" [ 16; 17 ]
    (numbers (Hls.next ~after:(Some 15) (at 12 6)));
  check_ints "none yet" [] (numbers (Hls.next ~after:(Some 15) (at 10 6)));
  check_ints "a late playlist" []
    (numbers (Hls.next ~after:(Some 16) (at 10 6)));
  check_ints "missed some" [ 40; 41 ]
    (numbers (Hls.next ~after:(Some 15) (at 40 2)));
  check_ints "began again" [ 1; 2; 3 ]
    (numbers (Hls.next ~after:(Some 900) (at 0 4)));
  check_ints "a film, whole" [ 0; 1; 2; 3 ]
    (numbers
       (Hls.next ~after:None
          (media ~base:"http://tv/" (live 0 4 ^ "#EXT-X-ENDLIST\n"))));
  check_ints "empty" [] (numbers (Hls.next ~after:(Some 3) (at 0 0)))

let ciphers () =
  let text =
    "#EXTM3U\n\
     #EXT-X-MEDIA-SEQUENCE:258\n\
     #EXT-X-KEY:METHOD=AES-128,URI=\"k?a=1,2\"\n\
     #EXTINF:4,\n\
     a.ts\n\
     #EXT-X-KEY:METHOD=AES-128,URI=\"k2\",IV=0x000102030405060708090A0B0C0D0E0F\n\
     #EXT-X-DISCONTINUITY\n\
     #EXTINF:4,\n\
     #EXT-X-BYTERANGE:100@20\n\
     b.ts\n\
     #EXT-X-KEY:METHOD=NONE\n\
     #EXT-X-MAP:URI=\"i.mp4\",BYTERANGE=\"9@1\"\n\
     #EXTINF:4,\n\
     #EXT-X-BYTERANGE:50\n\
     b.ts\n"
  in
  match (media ~base:"https://h/p/l.m3u8" text).segments with
  | [ a; b; c ] -> (
      (match (a.key, b.key, c.key) with
      | Some first, Some second, None ->
          check_text "the key" "https://h/p/k?a=1,2" first.address;
          check_text "of its number"
            (String.make 14 '\000' ^ "\001\002")
            first.vector;
          check_text "its own" (String.init 16 Char.chr) second.vector
      | _, _, _ -> Alcotest.fail "keys");
      Alcotest.(check bool) "cut" true (b.cut && (not a.cut) && not c.cut);
      match (b.part, c.part, c.start) with
      | ( Some { first = 20; length = 100 },
          Some { first = 120; length = 50 },
          Some ("https://h/p/i.mp4", Some { first = 1; length = 9 }) ) ->
          ()
      | _, _, _ -> Alcotest.fail "parts")
  | _ -> Alcotest.fail "three segments"

let protected () =
  let refused text =
    match Hls.parse ~base:"http://h/" text with
    | Ok _ -> "taken"
    | Error (`Hls `Protected) -> "protected"
    | Error (`Hls `Not_a_playlist) -> "no playlist"
  in
  check_text "a licensed player's" "protected"
    (refused
       "#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://x\"\n#EXTINF:1,\na");
  check_text "a page" "no playlist" (refused "<html>");
  check_text "nothing" "no playlist" (refused "")

let master =
  "#EXTM3U\n\
   #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"en\",URI=\"en.m3u8\"\n\
   #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"fr\",DEFAULT=YES,URI=\"fr.m3u8\"\n\
   #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"b\",NAME=\"in\"\n\
   #EXT-X-STREAM-INF:BANDWIDTH=800,RESOLUTION=640x360,CODECS=\"x,y\",AUDIO=\"a\"\n\
   low.m3u8\n\
   #EXT-X-STREAM-INF:BANDWIDTH=9000,RESOLUTION=1920x1080\n\
   high.m3u8\n\
   #EXT-X-STREAM-INF:BANDWIDTH=3000,RESOLUTION=1280x720,AUDIO=\"b\"\n\
   middle.m3u8\n"

let choices () =
  match Hls.parse ~base:"http://h/m.m3u8" master with
  | Ok (Variants variants) ->
      let best height =
        match Hls.best ~height variants with
        | Some { address; sound; _ } ->
            address ^ " " ^ Option.value sound ~default:"-"
        | None -> "none"
      in
      check_text "the finest that fits" "http://h/middle.m3u8 -" (best 720);
      check_text "with its sound" "http://h/low.m3u8 http://h/fr.m3u8"
        (best 400);
      check_text "the lowest" "http://h/low.m3u8 http://h/fr.m3u8" (best 100)
  | Ok (Media _) | Error (`Hls _) -> Alcotest.fail "no variants"

(* What a server sends is anything. *)
let anything =
  let text =
    QCheck2.Gen.(
      map (String.concat "\n")
        (list_size (0 -- 12)
           (oneof
              [
                string_printable;
                oneof_list
                  [
                    "#EXTM3U";
                    "#EXTINF:";
                    "#EXTINF:nan,";
                    "#EXTINF:-1 a=\"";
                    "#EXT-X-KEY:METHOD=AES-128,URI=\"k\",IV=0x";
                    "#EXT-X-KEY:=";
                    "#EXT-X-BYTERANGE:@";
                    "#EXT-X-MAP:URI=";
                    "a.ts";
                    "//";
                    "#EXT-X-STREAM-INF:";
                    "#EXT-X-STREAM-INF:AUDIO=\"";
                    "#EXT-X-MEDIA:TYPE=AUDIO";
                    "|";
                    "http://|=&";
                  ];
              ])))
  in
  QCheck2.Test.make ~name:"any text is read or refused" ~count:2000 text
    (fun text ->
      ignore (Playlist.parse text : Playlist.channel list);
      match Hls.parse ~base:text ("#EXTM3U\n" ^ text) with
      | Ok (Hls.Variants _ | Media _) | Error (`Hls _) -> true)

(* One pixel. *)
let png =
  "\137PNG\r\n\
   \026\n\
   \000\000\000\rIHDR\000\000\000\001\000\000\000\001\b\002\000\000\000\144wS\222\000\000\000\000IEND\174B`\130"

let pictures () =
  let sound = Alcotest.(check bool) in
  sound "whole" true (Channels.Png.sound png);
  sound "no PNG" true (Channels.Png.sound "\255\216\255\224");
  sound "empty" true (Channels.Png.sound "");
  sound "more after its end" true (Channels.Png.sound (png ^ "more"));
  for length = 8 to String.length png - 1 do
    sound "cut short" false (Channels.Png.sound (String.sub png 0 length))
  done;
  String.iteri
    (fun i c ->
      if i >= 8 then
        let damaged =
          String.mapi
            (fun at kept ->
              if at = i then Char.chr (Char.code c lxor 1) else kept)
            png
        in
        sound "damaged" false (Channels.Png.sound damaged))
    png

let names () =
  let same a b = check_text a (Channels.Names.key b) (Channels.Names.key a) in
  same "Суспільне Культура" "Suspilne Kultura";
  same "Перший.[UA-UA]" "Pershyi";
  same "НТН" "NTN HD";
  same "Óčko Star Ⓢ" "Ocko Star";
  same "BBC One" "bbc.one.hd";
  same "1+1" "1Plus1";
  check_text "its identifier" "skynews" (Channels.Names.id_key "Sky.News.HD.uk");
  check_text "a quality" "bbcone" (Channels.Names.id_key "BBCOne.uk@SD");
  check_text "nothing" "" (Channels.Names.key "(HD)");
  Alcotest.(check (option string))
    "country" (Some "uk")
    (Channels.Names.country "BBCOne.uk")

let instant text =
  match Ptime.of_rfc3339 text with
  | Ok (t, _, _) -> t
  | Error _ -> Alcotest.fail text

let guide =
  {|<?xml version="1.0"?><tv>
<channel id="BBC.One.HD.uk"><display-name lang="en">BBC One</display-name></channel>
<channel id="X.(+2).ua"><display-name>Перший</display-name></channel>
<channel id="Перший.[UA].ua"><display-name>Перший</display-name></channel>
<programme channel="BBC.One.HD.uk" start="20261211190000 +0100" stop="20261211190000 +0000">
 <title lang="en">Tom &amp; Jerry&apos;s &#x41;</title><desc>Run.</desc></programme>
<programme start='20261211190000 +0000' stop='20261211200000 +0000' channel='BBC.One.HD.uk'><title><![CDATA[News <1>]]></title></programme>
<programme channel="BBC.One.HD.uk" start="20261201190000 +0000" stop="20261201200000 +0000"><title>Old</title></programme>
<programme channel="X.(+2).ua" start="20261211180000" stop="20261211190000"><title>Late</title></programme>
<programme channel="Перший.[UA].ua" start="202612111800" stop="202612111900"><title>Новини</title></programme>
<programme channel="BBC.One.HD.uk" start="nonsense"><title>No</title></programme>
</tv>|}

let guide_channels =
  Playlist.parse
    "#EXTM3U\n\
     #EXTINF:-1 tvg-id=\"BBCOne.uk\",BBC One\n\
     http://tv/1\n\
     #EXTINF:-1 tvg-id=\"Pershyi.ua\",Pershyi\n\
     http://tv/2\n\
     #EXTINF:-1,Nobody\n\
     http://tv/3"

let read_guide pieces =
  let reader =
    Schedule.reader ~channels:guide_channels
      ~from:(instant "2026-12-11T00:00:00Z")
      ~until:(instant "2026-12-13T00:00:00Z")
  in
  List.iter (Schedule.feed reader) pieces;
  let t = Schedule.finish reader in
  List.map
    (fun c ->
      Array.to_list
        (Array.map
           (fun (p : Schedule.program) ->
             String.concat "|"
               [ Ptime.to_rfc3339 p.start; p.title; p.description ])
           (Schedule.programs t c)))
    guide_channels

let expected =
  [
    [
      "2026-12-11T18:00:00-00:00|Tom & Jerry's A|Run.";
      "2026-12-11T19:00:00-00:00|News <1>|";
    ];
    [ "2026-12-11T18:00:00-00:00|Новини|" ];
    [];
  ]

let schedules () =
  Alcotest.(check (list (list string))) "whole" expected (read_guide [ guide ]);
  Alcotest.(check (list (list string))) "nothing" [ []; []; [] ] (read_guide [])

let broken =
  QCheck2.Test.make ~name:"a schedule broken anywhere" ~count:200
    QCheck2.Gen.(int_range 1 400)
    (fun size ->
      let length = String.length guide in
      let pieces =
        List.init
          (((length - 1) / size) + 1)
          (fun i ->
            String.sub guide (i * size) (Int.min size (length - (i * size))))
      in
      List.equal (List.equal String.equal) expected (read_guide pieces))

let which () =
  let many =
    List.map
      (fun n -> "http://e/epg_" ^ n ^ ".xml.gz")
      [ "UK1"; "UA1"; "ALL_SOURCES1"; "IT1"; "BEIN1" ]
  in
  check_texts "their countries'"
    [ "http://e/epg_UK1.xml.gz"; "http://e/epg_UA1.xml.gz" ]
    (Schedule.wanted many guide_channels);
  check_texts "a few" [ "http://e/a.xml" ]
    (Schedule.wanted [ "http://e/a.xml" ] guide_channels);
  check_texts "named by a list"
    [ "http://e/a.xml"; "http://e/b.xml" ]
    (Playlist.schedules
       "#EXTM3U x-tvg-url=\"http://e/a.xml, http://e/b.xml\"\r\n#EXTINF")

(* NIST SP 800-38A, F.2.1, and its blocks' padding as openssl adds it. *)
let key = "\x2b\x7e\x15\x16\x28\xae\xd2\xa6\xab\xf7\x15\x88\x09\xcf\x4f\x3c"
let vector = String.init 16 Char.chr

let deciphered text ~size =
  match Channels.Cipher.create ~key ~vector with
  | None -> Alcotest.fail "no cipher"
  | Some cipher ->
      let rec go from =
        if from >= String.length text then [ Channels.Cipher.finish cipher ]
        else
          let size = Int.min size (String.length text - from) in
          let plain = Channels.Cipher.add cipher (String.sub text from size) in
          plain :: go (from + size)
      in
      String.concat "" (go 0)

let enciphered text =
  let module Cbc = Mirage_crypto.AES.CBC in
  let padding = 16 - (String.length text mod 16) in
  Cbc.encrypt ~key:(Cbc.of_secret key) ~iv:vector
    (text ^ String.make padding (Char.chr padding))

let cipher_of_the_standard () =
  let plain = "\x6b\xc1\xbe\xe2\x2e\x40\x9f\x96\xe9\x3d\x7e\x11\x73\x93\x17\x2a"
  and secret =
    "\x76\x49\xab\xac\x81\x19\xb2\x46\xce\xe9\x8e\x9b\x12\xe9\x19\x7d"
  in
  check_text "a block of it" secret (String.sub (enciphered plain) 0 16);
  check_text "read" plain (deciphered (enciphered plain) ~size:7);
  check_text "cut short, all before its last block is whole" plain
    (deciphered (secret ^ String.make 16 'x') ~size:32);
  Alcotest.(check bool)
    "a key that is not one" true
    (Option.is_none (Channels.Cipher.create ~key:"short" ~vector))

let cipher_in_pieces =
  QCheck2.Test.make ~name:"a segment deciphered, however it comes" ~count:500
    QCheck2.Gen.(pair (string_size (int_range 0 200)) (int_range 1 70))
    (fun (text, size) -> String.equal text (deciphered (enciphered text) ~size))

let () =
  let case name f = Alcotest.test_case name `Quick f in
  Alcotest.run "channels"
    [
      ("address", [ case "resolved" addresses ]);
      ("playlist", [ case "read" playlists ]);
      ( "hls",
        [
          case "a broadcast" broadcasts;
          case "enciphered" ciphers;
          case "deciphered" cipher_of_the_standard;
          QCheck_alcotest.to_alcotest cipher_in_pieces;
          case "refused" protected;
          case "variants" choices;
        ] );
      ("names", [ case "the same" names ]);
      ( "schedule",
        [
          case "read" schedules;
          case "which" which;
          QCheck_alcotest.to_alcotest broken;
        ] );
      ("logos", [ case "damaged" pictures ]);
      ("robust", [ QCheck_alcotest.to_alcotest anything ]);
    ]
