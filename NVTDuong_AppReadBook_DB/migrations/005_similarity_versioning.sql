-- UC21-UC22: bind similarity results to the exact moderation version.
-- Apply once after the base schema on MySQL 8.0.
ALTER TABLE similarity_check
  ADD COLUMN target_type VARCHAR(32) NOT NULL DEFAULT 'novel' AFTER status,
  ADD COLUMN target_id CHAR(36) NULL AFTER target_type,
  ADD COLUMN subject_chapter_id CHAR(36) NULL AFTER target_id,
  ADD COLUMN content_hash CHAR(64) NOT NULL DEFAULT '' AFTER subject_chapter_id,
  ADD COLUMN algorithm VARCHAR(64) NOT NULL DEFAULT 'word-5gram-containment-v1' AFTER content_hash,
  ADD COLUMN outcome TINYINT NOT NULL DEFAULT 0 COMMENT '0 none, 1 insufficient, 2 no match, 3 matches, 4 failed' AFTER algorithm,
  ADD COLUMN is_current TINYINT NOT NULL DEFAULT 1 AFTER outcome,
  ADD COLUMN source_word_count INT UNSIGNED NOT NULL DEFAULT 0 AFTER is_current;

UPDATE similarity_check SET target_id=novel_id WHERE target_id IS NULL;
ALTER TABLE similarity_check
  MODIFY target_id CHAR(36) NOT NULL,
  ADD KEY idx_similarity_target (target_type,target_id,created_at),
  ADD KEY idx_similarity_subject (novel_id,subject_chapter_id,is_current),
  ADD CONSTRAINT fk_similarity_subject_chapter FOREIGN KEY (subject_chapter_id)
    REFERENCES chapter(chapter_id) ON DELETE SET NULL,
  ADD CONSTRAINT ck_similarity_outcome CHECK (outcome BETWEEN 0 AND 4),
  ADD CONSTRAINT ck_similarity_current CHECK (is_current IN (0,1));

ALTER TABLE similarity_match
  ADD COLUMN shared_shingles INT UNSIGNED NOT NULL DEFAULT 0 AFTER similarity_percent,
  ADD COLUMN source_excerpt VARCHAR(1000) NULL AFTER shared_shingles,
  ADD COLUMN matched_excerpt VARCHAR(1000) NULL AFTER source_excerpt;
