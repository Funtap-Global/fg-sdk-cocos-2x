@echo off
REM ============================================================================
REM  wire-fgsdk-2x.bat -- Tu dong gan SDK vao project Android (FGSDK cho Cocos 2.4).
REM
REM  CHAY SAU khi Build -> Android LAN DAU (da sinh proj.android-studio).
REM  Copy file nay + wire-fgsdk-2x.ps1 vao ROOT project Cocos 2.4 roi DOUBLE-CLICK.
REM
REM  No se: copy glue+AAR (+ Native Advance da cai: fgsdk-modules\native-advance)+deps vao proj.android-studio, patch build.gradle /
REM         AppActivity.java / AndroidManifest.xml (backup .fgsdkbak, idempotent).
REM
REM  CO BUILD (thay define Unity FG_TEST_ADS / DISABLE_SDK_DEBUGGER) -- go trong cmd:
REM     wire-fgsdk-2x.bat                 ban phat hanh: ad that + TAT log SDK (mac dinh)
REM     wire-fgsdk-2x.bat -KeepSdkLog     giu log SDK (debug)
REM     wire-fgsdk-2x.bat -TestAds        ad unit AdMob = TEST ID cua Google (CHI de test)
REM  Moi lan chay ghi lai DUNG theo tham so (khong truyen = go co cu).
REM ============================================================================
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0wire-fgsdk-2x.ps1" %*
