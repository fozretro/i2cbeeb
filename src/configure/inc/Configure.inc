\ Time-Config shared sources. TnC.asm sets the opposite values for its own ROM.
\ Pin: bin/time-config/PIN

STANDALONE	= 0
CONFIG_ROMS	= 0
CONFIG_TIME	= 0
CONFIG_BAUD	= 0
CONFIG_DATA	= 0
CONFIG_IGNORE	= 0
CONFIG_LOUD	= 0
CONFIG_TV	= 0

NVR_NVRSize	= 17
DEFAULT_MODE	= 6
DEFAULT_TUBE	= 0
READ_ECONET_ID	= 0
ECONET_STATION	= 1
SCAN_LINKS	= 0
LINKS_VALUE	= 8
FIX_STATUS_SKIP = 1

INCLUDE "src/configure/inc/Constants.asm"
INCLUDE "src/configure/inc/Stubs.asm"
INCLUDE "src/configure/inc/NVRAM.asm"
NVRAM_SIZE = NVRAM_MAX_OFFSET

INCLUDE "refs/Time-Config/ROM/Header.asm"
INCLUDE "refs/Time-Config/ROM/Settings.asm"
INCLUDE "refs/Time-Config/ROM/Strings.asm"
INCLUDE "refs/Time-Config/ROM/Commands.asm"
INCLUDE "refs/Time-Config/ROM/Configure.asm"
