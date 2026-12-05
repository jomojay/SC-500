/* Day 11 - run in the portal Query editor (or SSMS) signed in as the Microsoft Entra admin.
   Synthetic data only. Replace the two bracketed names in section 2 before running it.
   Safe to re-run: objects are created only if missing; the probe user is recreated. */

------------------------------------------------------------
-- 1. Synthetic case table (10 rows) and an internal table nobody is granted
------------------------------------------------------------
IF OBJECT_ID('dbo.CaseRecords') IS NULL
CREATE TABLE dbo.CaseRecords (
    CaseId      int IDENTITY(1,1) PRIMARY KEY,
    ClientRef   varchar(20) NOT NULL,   -- synthetic identifier: the Always Encrypted target column
    Program     varchar(40) NOT NULL,
    Status      varchar(20) NOT NULL,
    OpenedOn    date        NOT NULL
);
IF OBJECT_ID('dbo.CaseNotesInternal') IS NULL
CREATE TABLE dbo.CaseNotesInternal (NoteId int IDENTITY(1,1) PRIMARY KEY, CaseId int, Note nvarchar(200));

IF NOT EXISTS (SELECT 1 FROM dbo.CaseRecords)
INSERT dbo.CaseRecords (ClientRef, Program, Status, OpenedOn) VALUES
 ('NCES-SYN-0001','Youth Pathways','Open','2026-08-03'),
 ('NCES-SYN-0002','Newcomer Skills','Open','2026-08-05'),
 ('NCES-SYN-0003','Trades Prep','Closed','2026-08-07'),
 ('NCES-SYN-0004','Youth Pathways','Open','2026-08-11'),
 ('NCES-SYN-0005','Career Restart','On hold','2026-08-14'),
 ('NCES-SYN-0006','Newcomer Skills','Open','2026-08-19'),
 ('NCES-SYN-0007','Trades Prep','Open','2026-08-22'),
 ('NCES-SYN-0008','Career Restart','Closed','2026-08-26'),
 ('NCES-SYN-0009','Youth Pathways','Open','2026-09-01'),
 ('NCES-SYN-0010','Newcomer Skills','Open','2026-09-04');
IF NOT EXISTS (SELECT 1 FROM dbo.CaseNotesInternal)
INSERT dbo.CaseNotesInternal (CaseId, Note) VALUES (1, N'Synthetic internal note - not for the app identity');

------------------------------------------------------------
-- 2. Contained database users (no server logins) + least privilege
--    [vm-sc500-probe]          = the probe VM's system-assigned identity (its name = VM name)
--    [GRP-Pathfinder-Developers] = Day 2 group
------------------------------------------------------------
-- Always recreate the probe user: a re-created VM gets a NEW identity (new SID) under the same name.
DROP USER IF EXISTS [vm-sc500-probe];
CREATE USER [vm-sc500-probe] FROM EXTERNAL PROVIDER;
IF DATABASE_PRINCIPAL_ID('GRP-Pathfinder-Developers') IS NULL
    CREATE USER [GRP-Pathfinder-Developers] FROM EXTERNAL PROVIDER;

IF DATABASE_PRINCIPAL_ID('app_case_reader') IS NULL
    CREATE ROLE app_case_reader;
GRANT SELECT ON OBJECT::dbo.CaseRecords TO app_case_reader;   -- one table, read only
ALTER ROLE app_case_reader ADD MEMBER [vm-sc500-probe];

GRANT VIEW DEFINITION ON SCHEMA::dbo TO [GRP-Pathfinder-Developers]; -- see schema, never rows

------------------------------------------------------------
-- 3. Evidence queries (screenshot the results)
------------------------------------------------------------
-- 3a. Who has what (expect: app_case_reader SELECT on CaseRecords; developers VIEW DEFINITION on dbo)
SELECT pr.name AS principal, pr.type_desc, pr.authentication_type_desc,
       pe.permission_name, pe.state_desc, pe.class_desc,
       COALESCE(OBJECT_NAME(pe.major_id), SCHEMA_NAME(pe.major_id)) AS securable
FROM sys.database_permissions pe
JOIN sys.database_principals pr ON pr.principal_id = pe.grantee_principal_id
WHERE pr.name IN ('app_case_reader','GRP-Pathfinder-Developers','vm-sc500-probe');

-- 3b. Your own connection is TLS-encrypted (expect encrypt_option = TRUE)
SELECT session_id, encrypt_option, protocol_type, auth_scheme, client_net_address
FROM sys.dm_exec_connections WHERE session_id = @@SPID;

-- 3c. TDE (expect encryption_state 3 = encrypted, encryptor_type ASYMMETRIC KEY / service-managed)
SELECT DB_NAME(database_id) AS db, encryption_state, encryption_state_desc, key_algorithm, key_length, encryptor_type
FROM sys.dm_database_encryption_keys;

-- 3d. Generate one FAILED statement for the audit log (expect Msg 208 or 229)
-- SELECT * FROM dbo.TableThatDoesNotExist;
