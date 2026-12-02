-- EmbedKit: create and initialise the database from scratch (production or any new environment).
--
-- Creates every table, key and index the app uses (same shape as prisma/schema.prisma plus the
-- SQL scripts in server/prisma/sql), seeds the integrations catalog and the first admin.
--
--   First admin: tduong@trustwell.com / Admin123@  (must change the password at first sign-in)
--
-- Run it as a login that can create databases, e.g.:
--   sqlcmd -S <rds-endpoint>,1433 -U <admin-user> -P '<password>' -C -i deploy/init_database.sql
-- Database name: Boomi (3 places in the "database" block below: DB_ID, CREATE DATABASE, USE). Change all three for another name.
-- Safe to re-run: every step checks whether it has already been applied, and existing rows are never changed.

SET NOCOUNT ON;
SET XACT_ABORT ON;
GO

/* ------------ database ------------ */
IF DB_ID(N'Boomi') IS NULL
    CREATE DATABASE [Boomi];
GO

USE [Boomi];
GO

/* ------------ IntegrationsCatalog ------------ */
IF OBJECT_ID(N'[dbo].[IntegrationsCatalog]', N'U') IS NULL
CREATE TABLE [dbo].[IntegrationsCatalog] (
    [id] VARCHAR(50) NOT NULL,
    [name] NVARCHAR(100) NOT NULL,
    [category] NVARCHAR(50) NOT NULL,
    [iconUrl] VARCHAR(500) NULL,
    -- Tier shown on the card: Standard or Premium
    [badge] NVARCHAR(50) NULL,
    -- Off = hidden for every customer
    [isGlobalActive] BIT NOT NULL CONSTRAINT [IntegrationsCatalog_isGlobalActive_df] DEFAULT 1,
    -- Planned but not released: "Coming soon" ribbon, cannot be opened
    [isComingSoon] BIT NOT NULL CONSTRAINT [IntegrationsCatalog_isComingSoon_df] DEFAULT 0,
    [createdAt] DATETIME2 NULL CONSTRAINT [IntegrationsCatalog_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL CONSTRAINT [IntegrationsCatalog_modifiedAt_df] DEFAULT SYSUTCDATETIME(),
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [IntegrationsCatalog_pkey] PRIMARY KEY CLUSTERED ([id])
);
GO

/* ------------ IntegrationSourceInfo ------------ */
-- Per host product (GF = Genesis, FLQ = FoodLogiQ) overrides. NULL fields fall back to the catalog;
-- isActive = 0 hides the integration for that product. No row = shown with the catalog values.
IF OBJECT_ID(N'[dbo].[IntegrationSourceInfo]', N'U') IS NULL
CREATE TABLE [dbo].[IntegrationSourceInfo] (
    [integrationId] VARCHAR(50) NOT NULL,
    [source] VARCHAR(10) NOT NULL,
    [name] NVARCHAR(100) NULL,
    [category] NVARCHAR(50) NULL,
    [iconUrl] VARCHAR(500) NULL,
    [badge] NVARCHAR(50) NULL,
    [isActive] BIT NOT NULL CONSTRAINT [IntegrationSourceInfo_isActive_df] DEFAULT 1,
    [createdAt] DATETIME2 NULL CONSTRAINT [IntegrationSourceInfo_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL CONSTRAINT [IntegrationSourceInfo_modifiedAt_df] DEFAULT SYSUTCDATETIME(),
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [IntegrationSourceInfo_pkey] PRIMARY KEY CLUSTERED ([integrationId], [source]),
    CONSTRAINT [IntegrationSourceInfo_integrationId_fkey] FOREIGN KEY ([integrationId])
        REFERENCES [dbo].[IntegrationsCatalog] ([id])
);
GO

/* ------------ Customer ------------ */
-- Either a Genesis customer (genesisId + genesisAuthToken) or a FoodLogiQ one
-- (flqCustomerId + flqUsername + flqPasswordHash); the other product's columns are NULL.
IF OBJECT_ID(N'[dbo].[Customer]', N'U') IS NULL
CREATE TABLE [dbo].[Customer] (
    [id] UNIQUEIDENTIFIER NOT NULL CONSTRAINT [Customer_id_df] DEFAULT NEWID(),
    [genesisId] VARCHAR(100) NULL,
    -- Replaced whenever Genesis accepts a new token at sign-in
    [genesisAuthToken] VARCHAR(255) NULL,
    [customerName] NVARCHAR(255) NULL,
    [flqCustomerId] VARCHAR(100) NULL,
    [flqUsername] NVARCHAR(256) NULL,
    [flqPasswordHash] NVARCHAR(255) NULL,
    [createdAt] DATETIME2 NOT NULL CONSTRAINT [Customer_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL CONSTRAINT [Customer_modifiedAt_df] DEFAULT SYSUTCDATETIME(),
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [Customer_pkey] PRIMARY KEY CLUSTERED ([id])
);
GO

-- Unique only when set (a customer has one product's id, the other is NULL)
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'Customer_genesisId_key' AND object_id = OBJECT_ID(N'[dbo].[Customer]'))
    CREATE UNIQUE NONCLUSTERED INDEX [Customer_genesisId_key] ON [dbo].[Customer] ([genesisId]) WHERE [genesisId] IS NOT NULL;
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'Customer_flqCustomerId_key' AND object_id = OBJECT_ID(N'[dbo].[Customer]'))
    CREATE UNIQUE NONCLUSTERED INDEX [Customer_flqCustomerId_key] ON [dbo].[Customer] ([flqCustomerId]) WHERE [flqCustomerId] IS NOT NULL;
GO

/* ------------ CustomerIntegration ------------ */
-- Per customer: isEnabled = shown (off = "Get Add-on"), isConfigured = wizard completed ("Connected")
IF OBJECT_ID(N'[dbo].[CustomerIntegration]', N'U') IS NULL
CREATE TABLE [dbo].[CustomerIntegration] (
    [customerId] UNIQUEIDENTIFIER NOT NULL,
    [integrationId] VARCHAR(50) NOT NULL,
    [isEnabled] BIT NOT NULL CONSTRAINT [CustomerIntegration_isEnabled_df] DEFAULT 0,
    [isConfigured] BIT NOT NULL CONSTRAINT [CustomerIntegration_isConfigured_df] DEFAULT 0,
    [createdAt] DATETIME2 NULL CONSTRAINT [CustomerIntegration_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL CONSTRAINT [CustomerIntegration_modifiedAt_df] DEFAULT SYSUTCDATETIME(),
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [CustomerIntegration_pkey] PRIMARY KEY CLUSTERED ([customerId], [integrationId]),
    CONSTRAINT [CustomerIntegration_customerId_fkey] FOREIGN KEY ([customerId]) REFERENCES [dbo].[Customer] ([id]),
    CONSTRAINT [CustomerIntegration_integrationId_fkey] FOREIGN KEY ([integrationId]) REFERENCES [dbo].[IntegrationsCatalog] ([id])
);
GO

/* ------------ ConnectionCredential (wizard step: Connection) ------------ */
IF OBJECT_ID(N'[dbo].[ConnectionCredential]', N'U') IS NULL
CREATE TABLE [dbo].[ConnectionCredential] (
    [id] UNIQUEIDENTIFIER NOT NULL CONSTRAINT [ConnectionCredential_id_df] DEFAULT NEWID(),
    [customerId] UNIQUEIDENTIFIER NOT NULL,
    [integrationId] VARCHAR(50) NOT NULL,
    -- JSON
    [configPayload] NVARCHAR(MAX) NOT NULL,
    [createdAt] DATETIME2 NULL CONSTRAINT [ConnectionCredential_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL,
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [ConnectionCredential_pkey] PRIMARY KEY CLUSTERED ([id]),
    CONSTRAINT [ConnectionCredential_customerId_fkey] FOREIGN KEY ([customerId]) REFERENCES [dbo].[Customer] ([id]),
    CONSTRAINT [ConnectionCredential_integrationId_fkey] FOREIGN KEY ([integrationId]) REFERENCES [dbo].[IntegrationsCatalog] ([id])
);
GO

/* ------------ DataSyncCredential (wizard step: Data sync) ------------ */
IF OBJECT_ID(N'[dbo].[DataSyncCredential]', N'U') IS NULL
CREATE TABLE [dbo].[DataSyncCredential] (
    [id] UNIQUEIDENTIFIER NOT NULL CONSTRAINT [DataSyncCredential_id_df] DEFAULT NEWID(),
    [customerId] UNIQUEIDENTIFIER NOT NULL,
    [integrationId] VARCHAR(50) NOT NULL,
    -- JSON
    [configPayload] NVARCHAR(MAX) NOT NULL,
    [createdAt] DATETIME2 NULL CONSTRAINT [DataSyncCredential_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL,
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [DataSyncCredential_pkey] PRIMARY KEY CLUSTERED ([id]),
    CONSTRAINT [DataSyncCredential_customerId_integrationId_key] UNIQUE NONCLUSTERED ([customerId], [integrationId]),
    CONSTRAINT [DataSyncCredential_customerId_fkey] FOREIGN KEY ([customerId]) REFERENCES [dbo].[Customer] ([id]),
    CONSTRAINT [DataSyncCredential_integrationId_fkey] FOREIGN KEY ([integrationId]) REFERENCES [dbo].[IntegrationsCatalog] ([id])
);
GO

/* ------------ ScheduleCredential (wizard step: Schedule / Delivery) ------------ */
IF OBJECT_ID(N'[dbo].[ScheduleCredential]', N'U') IS NULL
CREATE TABLE [dbo].[ScheduleCredential] (
    [id] UNIQUEIDENTIFIER NOT NULL CONSTRAINT [ScheduleCredential_id_df] DEFAULT NEWID(),
    [customerId] UNIQUEIDENTIFIER NOT NULL,
    [integrationId] VARCHAR(50) NOT NULL,
    -- JSON
    [configPayload] NVARCHAR(MAX) NOT NULL,
    [createdAt] DATETIME2 NULL CONSTRAINT [ScheduleCredential_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL,
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [ScheduleCredential_pkey] PRIMARY KEY CLUSTERED ([id]),
    CONSTRAINT [ScheduleCredential_customerId_integrationId_key] UNIQUE NONCLUSTERED ([customerId], [integrationId]),
    CONSTRAINT [ScheduleCredential_customerId_fkey] FOREIGN KEY ([customerId]) REFERENCES [dbo].[Customer] ([id]),
    CONSTRAINT [ScheduleCredential_integrationId_fkey] FOREIGN KEY ([integrationId]) REFERENCES [dbo].[IntegrationsCatalog] ([id])
);
GO

/* ------------ AdminUser (/admin console) ------------ */
IF OBJECT_ID(N'[dbo].[AdminUser]', N'U') IS NULL
CREATE TABLE [dbo].[AdminUser] (
    [id] UNIQUEIDENTIFIER NOT NULL CONSTRAINT [AdminUser_id_df] DEFAULT NEWID(),
    [email] NVARCHAR(256) NOT NULL,
    -- scrypt$N$r$p$salt$hash (base64url), see server/src/admin/auth.js
    [passwordHash] NVARCHAR(255) NOT NULL,
    [isActive] BIT NOT NULL CONSTRAINT [AdminUser_isActive_df] DEFAULT 1,
    -- Set for new users and after a reset: the temporary password must be changed at sign-in
    [mustChangePassword] BIT NOT NULL CONSTRAINT [AdminUser_mustChangePassword_df] DEFAULT 1,
    [failedLoginCount] INT NOT NULL CONSTRAINT [AdminUser_failedLoginCount_df] DEFAULT 0,
    [lockoutEnd] DATETIME2 NULL,
    [lastLoginAt] DATETIME2 NULL,
    -- Sessions issued before this are rejected
    [passwordChangedAt] DATETIME2 NULL,
    [createdAt] DATETIME2 NULL CONSTRAINT [AdminUser_createdAt_df] DEFAULT SYSUTCDATETIME(),
    [createdBy] UNIQUEIDENTIFIER NULL,
    [modifiedAt] DATETIME2 NULL CONSTRAINT [AdminUser_modifiedAt_df] DEFAULT SYSUTCDATETIME(),
    [modifiedBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [AdminUser_pkey] PRIMARY KEY CLUSTERED ([id]),
    CONSTRAINT [AdminUser_email_key] UNIQUE NONCLUSTERED ([email])
);
GO

/* ------------ AdminAuditLog (append-only) ------------ */
IF OBJECT_ID(N'[dbo].[AdminAuditLog]', N'U') IS NULL
CREATE TABLE [dbo].[AdminAuditLog] (
    [id] BIGINT IDENTITY(1, 1) NOT NULL,
    [action] NVARCHAR(50) NOT NULL,
    [email] NVARCHAR(256) NULL,
    [detail] NVARCHAR(500) NULL,
    [ip] NVARCHAR(45) NULL,
    [createdAt] DATETIME2 NOT NULL CONSTRAINT [AdminAuditLog_createdAt_df] DEFAULT SYSUTCDATETIME(),
    -- AdminUser.id; NULL for unknown emails / system
    [createdBy] UNIQUEIDENTIFIER NULL,
    CONSTRAINT [AdminAuditLog_pkey] PRIMARY KEY CLUSTERED ([id])
);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'AdminAuditLog_createdAt_idx' AND object_id = OBJECT_ID(N'[dbo].[AdminAuditLog]'))
    CREATE NONCLUSTERED INDEX [AdminAuditLog_createdAt_idx] ON [dbo].[AdminAuditLog] ([createdAt] DESC);
GO

/* ------------ seed: integrations catalog ------------ */
-- Only missing ids are inserted; existing rows (and admin changes to them) are kept.
INSERT INTO [dbo].[IntegrationsCatalog] ([id], [name], [category], [iconUrl], [badge], [isGlobalActive], [isComingSoon])
SELECT s.[id], s.[name], s.[category], s.[iconUrl], s.[badge], s.[isGlobalActive], s.[isComingSoon]
FROM (VALUES
    ('slack_integration', N'Slack',                  N'Communication', 'https://upload.wikimedia.org/wikipedia/commons/d/d5/Slack_icon_2019.svg',      N'Standard', 1, 0),
    ('ms-dynamics-365',   N'Microsoft Dynamics 365', N'',              'https://www.google.com/s2/favicons?domain=dynamics.microsoft.com&sz=64', N'Standard', 1, 0),
    ('google_suite',      N'Google Suite',           N'Productivity',  'https://api.iconify.design/logos/google-icon.svg?height=48',                N'Standard', 1, 1),
    ('teams',             N'Microsoft Teams',        N'Communication', 'https://api.iconify.design/logos/microsoft-teams.svg?height=48',            N'Standard', 1, 1),
    ('oracle',            N'Oracle PLM Cloud',       N'Data',          'https://api.iconify.design/logos/oracle.svg?height=48',                     N'Premium',  1, 0),
    ('oracle_gsm',        N'Oracle GSM',             N'Supply Chain',  'https://api.iconify.design/logos/oracle.svg?height=48',                     N'Premium',  1, 1),
    ('netsuite',          N'NetSuite',               N'ERP',           'https://www.svgrepo.com/show/342094/oracle-netsuite.svg',                   N'Premium',  1, 1),
    ('sap_s4hana',        N'SAP S/4HANA',            N'Enterprise',    'https://www.svgrepo.com/show/342191/sap.svg',                               N'Premium',  1, 1)
) AS s ([id], [name], [category], [iconUrl], [badge], [isGlobalActive], [isComingSoon])
WHERE NOT EXISTS (SELECT 1 FROM [dbo].[IntegrationsCatalog] c WHERE c.[id] = s.[id]);
GO

/* ------------ seed: per-product rows ------------ */
INSERT INTO [dbo].[IntegrationSourceInfo] ([integrationId], [source], [isActive])
SELECT s.[integrationId], s.[source], 1
FROM (VALUES
    ('slack_integration', 'GF'),
    ('google_suite',      'GF'),
    ('teams',             'GF'),
    ('oracle',            'GF'),
    ('oracle_gsm',        'GF'),
    ('oracle_gsm',        'FLQ'),
    ('netsuite',          'GF'),
    ('sap_s4hana',        'GF')
) AS s ([integrationId], [source])
WHERE NOT EXISTS (
    SELECT 1 FROM [dbo].[IntegrationSourceInfo] i
    WHERE i.[integrationId] = s.[integrationId] AND i.[source] = s.[source]
);
GO

/* ------------ seed: first admin ------------ */
-- tduong@trustwell.com / Admin123@ ; mustChangePassword = 1 forces a new password at first sign-in.
-- Hash made with server/scripts/hash-password.js (npm run hash-password).
IF NOT EXISTS (SELECT 1 FROM [dbo].[AdminUser] WHERE [email] = N'tduong@trustwell.com')
    INSERT INTO [dbo].[AdminUser] ([email], [passwordHash], [isActive], [mustChangePassword])
    VALUES (
        N'tduong@trustwell.com',
        N'scrypt$32768$8$1$QmlhVhL6VmMnmzc11jdWuw$xnqqZ695OPISSFrMvy5YPniAj1Hlqik9ky4m9M6b3fvrm4-4JxLSw4TGuTsZ-SJv9t5K-wtbNgtKnIC963rTNQ',
        1,
        1
    );
GO

PRINT 'EmbedKit database is ready.';
GO
