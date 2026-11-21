# Inherit mobile mini common Lineage stuff
$(call inherit-product, vendor/arfox/config/common_mobile_mini.mk)

# Inherit tablet common Lineage stuff
$(call inherit-product, vendor/arfox/config/tablet.mk)

$(call inherit-product, vendor/arfox/config/telephony.mk)
