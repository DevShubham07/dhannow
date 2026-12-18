-- V100 declared sha256 as char(64) but LoanDocument maps a varchar, so with ddl-auto: validate the app
-- refused to boot on a real database. The tests missed it: their application.yml replaced the main one and
-- dropped the validate setting (now restored there).
alter table loan_document alter column sha256 type varchar(64);
