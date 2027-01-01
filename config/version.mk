PRODUCT_VERSION_MAJOR = 24
PRODUCT_VERSION_MINOR = 0

ifeq ($(LINEAGE_VERSION_APPEND_TIME_OF_DAY),true)
    LINEAGE_BUILD_DATE := $(shell date -u +%Y%m%d_%H%M%S)
else
    LINEAGE_BUILD_DATE := $(shell date -u +%Y%m%d)
endif

# Set LINEAGE_BUILDTYPE from the env RELEASE_TYPE, for jenkins compat

ifndef LINEAGE_BUILDTYPE
    ifdef RELEASE_TYPE
        # Starting with "LINEAGE_" is optional
        RELEASE_TYPE := $(shell echo $(RELEASE_TYPE) | sed -e 's|^LINEAGE_||g')
        LINEAGE_BUILDTYPE := $(RELEASE_TYPE)
    endif
endif

# Filter out random types, so it'll reset to UNOFFICIAL
ifeq ($(filter RELEASE NIGHTLY SNAPSHOT EXPERIMENTAL,$(LINEAGE_BUILDTYPE)),)
    LINEAGE_BUILDTYPE := UNOFFICIAL
    LINEAGE_EXTRAVERSION :=
endif

ifeq ($(LINEAGE_BUILDTYPE), UNOFFICIAL)
    ifneq ($(TARGET_UNOFFICIAL_BUILD_ID),)
        LINEAGE_EXTRAVERSION := -$(TARGET_UNOFFICIAL_BUILD_ID)
    endif
endif

ifneq ($(wildcard vendor/arfox-priv/keys/keys.mk vendor/lineage-priv/keys/keys.mk),)
    LINEAGE_VERSION_SUFFIX := $(LINEAGE_BUILD_DATE)$(LINEAGE_EXTRAVERSION)-$(LINEAGE_BUILD)
else
    LINEAGE_VERSION_SUFFIX := $(LINEAGE_BUILD_DATE)-$(LINEAGE_BUILDTYPE)$(LINEAGE_EXTRAVERSION)-$(LINEAGE_BUILD)
endif

# Internal version
LINEAGE_VERSION := $(PRODUCT_VERSION_MAJOR).$(PRODUCT_VERSION_MINOR)-$(LINEAGE_VERSION_SUFFIX)

# Display version
LINEAGE_DISPLAY_VERSION := $(PRODUCT_VERSION_MAJOR)-$(LINEAGE_VERSION_SUFFIX)

# ArfoxOS version / updater properties
ARFOX_VERSION := 3.0
ARFOX_BUILD_DATE := $(shell date -u +%s)
ARFOX_DEVICE := $(if $(LINEAGE_BUILD),$(LINEAGE_BUILD),$(TARGET_DEVICE))
ARFOX_OTA_URI := https://raw.githubusercontent.com/ArfoxOS/android_vendor_Arfox-OTA/17/devices/{device}.json

PRODUCT_PRODUCT_PROPERTIES += \
    ro.arfox.version=$(ARFOX_VERSION)-$(LINEAGE_VERSION_SUFFIX) \
    ro.arfox.build.version=$(ARFOX_VERSION) \
    ro.arfox.build.date=$(ARFOX_BUILD_DATE) \
    ro.arfox.build.type=$(LINEAGE_BUILDTYPE) \
    ro.arfox.device=$(ARFOX_DEVICE) \
    arfox.updater.uri=$(ARFOX_OTA_URI)
