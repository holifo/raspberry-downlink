-- v1.11.0: viewers' likes of a capture's pictures, one per browser (CapturesController::likeAction).
-- liker = sha256 of the browser's rd1_liker cookie; ip = sha256 of the address, only to slow a flood
CREATE TABLE IF NOT EXISTS image_likes (
  id integer PRIMARY KEY AUTOINCREMENT,
  pass_id integer NOT NULL,         -- decoded_passes.id
  image text NOT NULL,              -- the picture's name after the pass's file path, e.g. -SSTV_1.jpg
  liker text NOT NULL,
  ip text NOT NULL DEFAULT '',
  ts integer NOT NULL,
  UNIQUE (pass_id, image, liker)
);
CREATE INDEX IF NOT EXISTS image_likes_pass ON image_likes (pass_id);
CREATE INDEX IF NOT EXISTS image_likes_ip ON image_likes (ip, ts);
