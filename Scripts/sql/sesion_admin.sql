-- ============================================================
-- sesion_admin.sql
-- Prepara la sesion de administrador que abre Scripts/conectar.sh:
-- PDB FREEPDB1, esquema combustible por defecto y formato de salida.
-- La sesion queda abierta (no termina con EXIT).
-- ============================================================
SET FEEDBACK OFF
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET SERVEROUTPUT ON SIZE UNLIMITED
SET LINESIZE 200
SET PAGESIZE 50
SET FEEDBACK ON
SET SQLPROMPT "FREEPDB1 combustible> "
PROMPT Conectado como SYSDBA a FREEPDB1 (esquema por defecto: combustible). EXIT para salir.
