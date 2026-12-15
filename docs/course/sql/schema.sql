/* ============================================================================
   «مِدى» — نظام قياس المدى الحركي للرقبة وتوثيق الجلسات
   مشروع مادة البرمجة التكاملية — SQL Server 2019+
   يشغَّل مرة واحدة على خادم محلي أو Azure SQL
   ============================================================================ */

IF DB_ID(N'MidaDb') IS NULL
    CREATE DATABASE MidaDb;
GO

USE MidaDb;
GO

/* ---------------------------------------------------------------- 1) الأخصائيون */
IF OBJECT_ID(N'dbo.Specialists', N'U') IS NULL
CREATE TABLE dbo.Specialists
(
    Id           INT IDENTITY(1,1) NOT NULL,
    FullName     NVARCHAR(120)     NOT NULL,
    Email        NVARCHAR(160)     NOT NULL,
    PasswordHash NVARCHAR(255)     NOT NULL,
    Role         TINYINT           NOT NULL CONSTRAINT DF_Specialists_Role DEFAULT (1), -- 1=أخصائي 2=مدير
    ClinicName   NVARCHAR(120)     NULL,
    CreatedAt    DATETIME2(0)      NOT NULL CONSTRAINT DF_Specialists_CreatedAt DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT PK_Specialists PRIMARY KEY (Id),
    CONSTRAINT UQ_Specialists_Email UNIQUE (Email),
    CONSTRAINT CK_Specialists_Role CHECK (Role IN (1, 2))
);
GO

/* --------------------------------------------------------------------- 2) المرضى */
IF OBJECT_ID(N'dbo.Patients', N'U') IS NULL
CREATE TABLE dbo.Patients
(
    Id           INT IDENTITY(1,1) NOT NULL,
    FullName     NVARCHAR(120)     NOT NULL,
    BirthDate    DATE              NOT NULL,
    Gender       TINYINT           NOT NULL,               -- 1=ذكر 2=أنثى
    Phone        NVARCHAR(25)      NULL,
    Diagnosis    NVARCHAR(200)     NULL,
    SpecialistId INT               NOT NULL,
    CreatedAt    DATETIME2(0)      NOT NULL CONSTRAINT DF_Patients_CreatedAt DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT PK_Patients PRIMARY KEY (Id),
    CONSTRAINT FK_Patients_Specialists FOREIGN KEY (SpecialistId)
        REFERENCES dbo.Specialists (Id) ON DELETE NO ACTION,
    CONSTRAINT CK_Patients_Gender CHECK (Gender IN (1, 2)),
    CONSTRAINT CK_Patients_BirthDate CHECK (BirthDate > '1900-01-01')
);
GO

CREATE INDEX IX_Patients_SpecialistId ON dbo.Patients (SpecialistId);
GO

/* ------------------------------------------------------------------- 3) الأجهزة */
IF OBJECT_ID(N'dbo.Devices', N'U') IS NULL
CREATE TABLE dbo.Devices
(
    Id           INT IDENTITY(1,1) NOT NULL,
    SerialNumber NVARCHAR(60)      NOT NULL,
    DeviceType   TINYINT           NOT NULL,  -- 1=كاميرا الهاتف 2=MPU6050 3=إدخال يدوي
    Notes        NVARCHAR(200)     NULL,
    LastSeenAt   DATETIME2(0)      NULL,

    CONSTRAINT PK_Devices PRIMARY KEY (Id),
    CONSTRAINT UQ_Devices_Serial UNIQUE (SerialNumber),
    CONSTRAINT CK_Devices_Type CHECK (DeviceType IN (1, 2, 3))
);
GO

/* ------------------------------------------------------------------ 4) التمارين */
IF OBJECT_ID(N'dbo.ExerciseTypes', N'U') IS NULL
CREATE TABLE dbo.ExerciseTypes
(
    Id            INT IDENTITY(1,1) NOT NULL,
    Name          NVARCHAR(80)      NOT NULL,
    Axis          TINYINT           NOT NULL,   -- 1=Pitch(ثني/بسط) 2=Roll(ميل) 3=Yaw(دوران)
    Direction     TINYINT           NOT NULL,   -- 1=أمام 2=خلف 3=يمين 4=يسار
    TargetDegrees SMALLINT          NOT NULL,
    Instructions  NVARCHAR(400)     NULL,
    IsActive      BIT               NOT NULL CONSTRAINT DF_ExerciseTypes_IsActive DEFAULT (1),

    CONSTRAINT PK_ExerciseTypes PRIMARY KEY (Id),
    CONSTRAINT UQ_ExerciseTypes_Axis_Direction UNIQUE (Axis, Direction),
    CONSTRAINT CK_ExerciseTypes_Axis CHECK (Axis IN (1, 2, 3)),
    CONSTRAINT CK_ExerciseTypes_Direction CHECK (Direction IN (1, 2, 3, 4)),
    CONSTRAINT CK_ExerciseTypes_Target CHECK (TargetDegrees BETWEEN 5 AND 120)
);
GO

/* ------------------------------------------------------------------ 5) الجلسات */
IF OBJECT_ID(N'dbo.Sessions', N'U') IS NULL
CREATE TABLE dbo.Sessions
(
    Id        INT IDENTITY(1,1) NOT NULL,
    PatientId INT               NOT NULL,
    DeviceId  INT               NULL,
    StartedAt DATETIME2(0)      NOT NULL CONSTRAINT DF_Sessions_StartedAt DEFAULT (SYSUTCDATETIME()),
    EndedAt   DATETIME2(0)      NULL,
    Status    TINYINT           NOT NULL CONSTRAINT DF_Sessions_Status DEFAULT (1), -- 1=جارية 2=مكتملة 3=ملغاة
    Notes     NVARCHAR(500)     NULL,

    CONSTRAINT PK_Sessions PRIMARY KEY (Id),
    CONSTRAINT FK_Sessions_Patients FOREIGN KEY (PatientId)
        REFERENCES dbo.Patients (Id) ON DELETE CASCADE,
    CONSTRAINT FK_Sessions_Devices FOREIGN KEY (DeviceId)
        REFERENCES dbo.Devices (Id) ON DELETE SET NULL,
    CONSTRAINT CK_Sessions_Status CHECK (Status IN (1, 2, 3)),
    CONSTRAINT CK_Sessions_EndedAt CHECK (EndedAt IS NULL OR EndedAt >= StartedAt)
);
GO

CREATE INDEX IX_Sessions_PatientId_StartedAt ON dbo.Sessions (PatientId, StartedAt DESC);
GO

/* ------------------------------------------------------------ 6) عينات الزوايا */
IF OBJECT_ID(N'dbo.MotionSamples', N'U') IS NULL
CREATE TABLE dbo.MotionSamples
(
    Id             BIGINT IDENTITY(1,1) NOT NULL,
    SessionId      INT                  NOT NULL,
    ExerciseTypeId INT                  NOT NULL,
    OffsetMs       INT                  NOT NULL,  -- الزمن من بداية التمرين
    Pitch          DECIMAL(6,2)         NOT NULL,
    Roll           DECIMAL(6,2)         NOT NULL,
    Yaw            DECIMAL(6,2)         NOT NULL,
    Confidence     TINYINT              NULL,      -- ثقة ML Kit 0..100

    CONSTRAINT PK_MotionSamples PRIMARY KEY (Id),
    CONSTRAINT FK_MotionSamples_Sessions FOREIGN KEY (SessionId)
        REFERENCES dbo.Sessions (Id) ON DELETE CASCADE,
    CONSTRAINT FK_MotionSamples_Exercises FOREIGN KEY (ExerciseTypeId)
        REFERENCES dbo.ExerciseTypes (Id) ON DELETE NO ACTION,
    CONSTRAINT CK_MotionSamples_Offset CHECK (OffsetMs >= 0),
    CONSTRAINT CK_MotionSamples_Range CHECK (Pitch BETWEEN -180 AND 180
                                         AND Roll  BETWEEN -180 AND 180
                                         AND Yaw   BETWEEN -180 AND 180)
);
GO

CREATE INDEX IX_MotionSamples_Session_Exercise
    ON dbo.MotionSamples (SessionId, ExerciseTypeId, OffsetMs);
GO

/* ------------------------------------------------------- 7) نتائج كل تمرين ❖ */
IF OBJECT_ID(N'dbo.RangeResults', N'U') IS NULL
CREATE TABLE dbo.RangeResults
(
    Id               INT IDENTITY(1,1) NOT NULL,
    SessionId        INT               NOT NULL,
    ExerciseTypeId   INT               NOT NULL,
    MinDeg           DECIMAL(6,2)      NOT NULL,
    MaxDeg           DECIMAL(6,2)      NOT NULL,
    RangeDeg         DECIMAL(6,2)      NOT NULL,
    AvgDeg           DECIMAL(6,2)      NULL,
    SymmetryPercent  DECIMAL(5,2)      NULL,   -- التماثل بين الجانبين
    SeverityGrade    TINYINT           NOT NULL, -- 1=طبيعي 2=بسيط 3=متوسط 4=شديد

    CONSTRAINT PK_RangeResults PRIMARY KEY (Id),
    CONSTRAINT FK_RangeResults_Sessions FOREIGN KEY (SessionId)
        REFERENCES dbo.Sessions (Id) ON DELETE CASCADE,
    CONSTRAINT FK_RangeResults_Exercises FOREIGN KEY (ExerciseTypeId)
        REFERENCES dbo.ExerciseTypes (Id) ON DELETE NO ACTION,
    CONSTRAINT UQ_RangeResults_Session_Exercise UNIQUE (SessionId, ExerciseTypeId),
    CONSTRAINT CK_RangeResults_Grade CHECK (SeverityGrade IN (1, 2, 3, 4)),
    CONSTRAINT CK_RangeResults_Symmetry CHECK (SymmetryPercent IS NULL
                                           OR SymmetryPercent BETWEEN 0 AND 100)
);
GO

/* ------------------------------------------------------------------ 8) التقارير */
IF OBJECT_ID(N'dbo.Reports', N'U') IS NULL
CREATE TABLE dbo.Reports
(
    Id           INT IDENTITY(1,1) NOT NULL,
    SessionId    INT               NOT NULL,
    SpecialistId INT               NOT NULL,
    Summary      NVARCHAR(1000)    NOT NULL,
    Recommendation NVARCHAR(1000)  NULL,
    CreatedAt    DATETIME2(0)      NOT NULL CONSTRAINT DF_Reports_CreatedAt DEFAULT (SYSUTCDATETIME()),

    CONSTRAINT PK_Reports PRIMARY KEY (Id),
    CONSTRAINT FK_Reports_Sessions FOREIGN KEY (SessionId)
        REFERENCES dbo.Sessions (Id) ON DELETE CASCADE,
    CONSTRAINT FK_Reports_Specialists FOREIGN KEY (SpecialistId)
        REFERENCES dbo.Specialists (Id) ON DELETE NO ACTION,
    CONSTRAINT UQ_Reports_Session UNIQUE (SessionId)   -- تقرير واحد لكل جلسة
);
GO

/* ============================================================ بيانات تجريبية */
IF NOT EXISTS (SELECT 1 FROM dbo.Specialists)
BEGIN
    INSERT INTO dbo.Specialists (FullName, Email, PasswordHash, Role, ClinicName)
    VALUES (N'سيماء الجعمي', N'specialist@mida.app', N'$2b$12$REPLACE_WITH_REAL_HASH', 1, N'مركز التأهيل');
END
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Patients)
BEGIN
    INSERT INTO dbo.Patients (FullName, BirthDate, Gender, Phone, Diagnosis, SpecialistId)
    VALUES (N'أحمد سالم',   '1989-04-12', 1, N'770000001', N'إصابة حبل شوكي عنقي', 1),
           (N'مريم عبدالله','1995-11-03', 2, N'770000002', N'تصلب متعدد', 1);
END
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Devices)
BEGIN
    INSERT INTO dbo.Devices (SerialNumber, DeviceType, Notes)
    VALUES (N'PHONE-CAM-01', 1, N'كاميرا أمامية لهاتف الأخصائي'),
           (N'ESP32-MPU-01', 2, N'لوحة ESP32 مع MPU6050');
END
GO

IF NOT EXISTS (SELECT 1 FROM dbo.ExerciseTypes)
BEGIN
    INSERT INTO dbo.ExerciseTypes (Name, Axis, Direction, TargetDegrees, Instructions)
    VALUES (N'ثني الرقبة للأمام',   1, 1, 50, N'أنزل الذقن نحو الصدر ببطء ثم عد للوضع المحايد'),
           (N'بسط الرقبة للخلف',    1, 2, 45, N'ارفع الرأس للخلف بلطف دون ألم'),
           (N'دوران يمين',          3, 3, 60, N'التفت يميناً حتى نهاية المدى المريح'),
           (N'دوران يسار',          3, 4, 60, N'التفت يساراً حتى نهاية المدى المريح'),
           (N'ميل جانبي يمين',      2, 3, 40, N'أمِل الرأس نحو الكتف الأيمن'),
           (N'ميل جانبي يسار',      2, 4, 40, N'أمِل الرأس نحو الكتف الأيسر');
END
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Sessions)
BEGIN
    INSERT INTO dbo.Sessions (PatientId, DeviceId, StartedAt, EndedAt, Status, Notes)
    VALUES (1, 1, DATEADD(DAY, -7, SYSUTCDATETIME()), DATEADD(DAY, -7, DATEADD(MINUTE, 12, SYSUTCDATETIME())), 2, N'جلسة خط أساس'),
           (1, 1, SYSUTCDATETIME(), NULL, 1, N'جلسة متابعة');
END
GO

IF NOT EXISTS (SELECT 1 FROM dbo.MotionSamples)
BEGIN
    INSERT INTO dbo.MotionSamples (SessionId, ExerciseTypeId, OffsetMs, Pitch, Roll, Yaw, Confidence)
    VALUES (1, 3, 500,  2.10, 1.40, 12.50, 92),
           (1, 3, 900,  2.40, 1.60, 38.20, 90),
           (1, 3, 1400, 2.70, 1.80, 61.30, 88),
           (1, 3, 1900, 2.50, 1.70, 58.90, 91),
           (1, 4, 500,  1.90, 1.20, -10.40, 90),
           (1, 4, 1000, 2.00, 1.30, -34.70, 89),
           (1, 4, 1500, 2.20, 1.45, -52.10, 87);
END
GO

IF NOT EXISTS (SELECT 1 FROM dbo.RangeResults)
BEGIN
    INSERT INTO dbo.RangeResults (SessionId, ExerciseTypeId, MinDeg, MaxDeg, RangeDeg, AvgDeg, SymmetryPercent, SeverityGrade)
    VALUES (1, 3, 2.10, 61.30, 59.20, 42.70, 100.00, 2),   -- دوران يمين: بسيط
           (1, 4, -52.10, -10.40, 41.70, -32.40, 70.40, 3); -- دوران يسار: متوسط + عدم تماثل
END
GO

IF NOT EXISTS (SELECT 1 FROM dbo.Reports)
BEGIN
    INSERT INTO dbo.Reports (SessionId, SpecialistId, Summary, Recommendation)
    VALUES (1, 1,
            N'مدى الدوران إلى اليمين مقبول، وإلى اليسار محدود مع عدم تماثل بنسبة 70% لصالح اليمين.',
            N'تمارين إطالة للعضلة القصية الجانبية اليسرى، وإعادة القياس بعد أسبوعين.');
END
GO

/* ============================================================ استعلامات جاهزة */
GO
IF OBJECT_ID(N'dbo.vw_SessionSummary', N'V') IS NOT NULL DROP VIEW dbo.vw_SessionSummary;
GO
CREATE VIEW dbo.vw_SessionSummary
AS
SELECT  s.Id                AS SessionId,
        p.FullName          AS PatientName,
        s.StartedAt,
        s.Status,
        COUNT(r.Id)         AS MeasuredAxes,
        CAST(AVG(CAST(r.RangeDeg AS DECIMAL(6,2))) AS DECIMAL(6,2)) AS AverageRange,
        CAST(AVG(CAST(ISNULL(r.SymmetryPercent, 100) AS DECIMAL(5,2))) AS DECIMAL(5,2)) AS AverageSymmetry
FROM dbo.Sessions s
JOIN dbo.Patients p ON p.Id = s.PatientId
LEFT JOIN dbo.RangeResults r ON r.SessionId = s.Id
GROUP BY s.Id, p.FullName, s.StartedAt, s.Status;
GO

/* مخطط تطور مريض واحد على محور واحد (يُرسم في التطبيق) */
-- SELECT s.StartedAt, r.RangeDeg, r.SymmetryPercent
-- FROM dbo.Sessions s
-- JOIN dbo.RangeResults r ON r.SessionId = s.Id
-- WHERE s.PatientId = 1 AND r.ExerciseTypeId = 3
-- ORDER BY s.StartedAt;
