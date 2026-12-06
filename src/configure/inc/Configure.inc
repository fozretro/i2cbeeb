\ Time-Config shared sources. The symbols below are read by those files.
\ Standalone Time & Config sets the opposite values in its own TnC.asm.
\ Pin: bin/time-config/PIN

I2CBEEB		= 1
CONFIG_TIME	= 0
CONFIG_BAUD	= 0
CONFIG_DATA	= 0
CONFIG_IGNORE	= 0
CONFIG_LOUD	= 0
CONFIG_TV	= 0

INCLUDE "src/configure/inc/Constants.asm"
INCLUDE "src/configure/inc/Stubs.asm"
INCLUDE "src/configure/inc/NVRAM.asm"

INCLUDE "refs/Time-Config/ROM/Header.asm"
INCLUDE "refs/Time-Config/ROM/Settings.asm"
INCLUDE "refs/Time-Config/ROM/Strings.asm"
INCLUDE "refs/Time-Config/ROM/Commands.asm"
INCLUDE "refs/Time-Config/ROM/Configure.asm"
