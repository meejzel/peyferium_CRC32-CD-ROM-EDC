KERNEL_MODULE_VERSION          = 1.3
KERNEL_MODULE_SITE             = package/kernel_module/src
KERNEL_MODULE_SITE_METHOD      = local
KERNEL_MODULE_SITE_PATH        = $(TOPDIR)/package/kernel_module/src

KERNEL_MODULE_DEPENDENCIES     = linux

obj-m := kernel_module.o

define KERNEL_MODULE_BUILD_CMDS
	$(MAKE) -C "$(LINUX_DIR)" \
		M="$(KERNEL_MODULE_SITE_PATH)" \
		CROSS_COMPILE="$(TARGET_CROSS)" \
		ARCH=riscv \
		modules
endef

define KERNEL_MODULE_INSTALL_TARGET_CMDS
	$(INSTALL) -d -m 0755 \
		"$(TARGET_DIR)/lib/modules/$(KERNEL_VERSION)/extra"
	$(INSTALL) -m 0644 \
		"$(KERNEL_MODULE_SITE_PATH)/kernel_module.ko" \
		"$(TARGET_DIR)/lib/modules/$(KERNEL_VERSION)/extra/kernel_module.ko"
endef

$(eval $(kernel-module))
$(eval $(generic-package))