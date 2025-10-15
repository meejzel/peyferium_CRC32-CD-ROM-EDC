#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/io.h>
#include <linux/ioport.h>
#include <linux/kobject.h>
#include <linux/sysfs.h>

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Ejzel Milosz");
MODULE_DESCRIPTION("SYKOM: SYSFS driver dla crc32-cd-rom-edc");
MODULE_VERSION("0.03");

#define DRIVER_NAME      "kernel_module"
#define SYSFS_DIRNAME    "sykt_crc32sys"

// baza MMIO w QEMU
#define SYKT_GPIO_BASE   0x00100000
#define SYKT_GPIO_SIZE   0x1000

// przesunięcia rejestrów w MMIO
#define OFF_IN       0x0260  // zapis bajtu
#define OFF_STATE    0x0268  // odczyt statusu
#define OFF_RESULT   0x0270  // odczyt wyniku CRC
#define OFF_CTRL     0x0278  // zapis polecenia

static void __iomem *base;
static struct kobject *crc_kobj;

// write-only: wpis jednego bajtu do OFF_IN
static ssize_t dsejmi_store(struct kobject *kobj,
                            struct kobj_attribute *attr,
                            const char *buf, size_t count)
{
    unsigned long v;
    if (kstrtoul(buf, 0, &v))
        return -EINVAL;
    // tylko najniższy bajt
    iowrite8((u8)(v & 0xFF), base + OFF_IN);
    return count;
}
static struct kobj_attribute dsejmi_attr = __ATTR_WO(dsejmi);

// zapis komendy do rejestru (CLR/SETPTR0/START)
static ssize_t dtejmi_store(struct kobject *kobj,
                            struct kobj_attribute *attr,
                            const char *buf, size_t count)
{
    unsigned long v;
    if (kstrtoul(buf, 0, &v))
        return -EINVAL;
    // 32-bitowy zapis: bit2 = START, bit0 = CLR, bit1 = SETPTR0
    iowrite32((u32)v, base + OFF_CTRL);
    return count;
}
static struct kobj_attribute dtejmi_attr = __ATTR_WO(dtejmi);

// read-only: odczyt statusu (busy, full, empty, done)
static ssize_t dcejmi_show(struct kobject *kobj,
                           struct kobj_attribute *attr, char *buf)
{
    u32 st = ioread32(base + OFF_STATE);
    return sprintf(buf, "0x%08x\n", st);
}
static struct kobj_attribute dcejmi_attr = __ATTR_RO(dcejmi);

// read-only: odczyt wyniku CRC-32
static ssize_t drejmi_show(struct kobject *kobj,
                           struct kobj_attribute *attr, char *buf)
{
    u32 r = ioread32(base + OFF_RESULT);
    return sprintf(buf, "0x%08x\n", r);
}
static struct kobj_attribute drejmi_attr = __ATTR_RO(drejmi);

// lista atrybutów - plikow sysfs
static struct attribute *crc_attrs[] = {
    &dsejmi_attr.attr,
    &dtejmi_attr.attr,
    &dcejmi_attr.attr,
    &drejmi_attr.attr,
    NULL,
};
static struct attribute_group crc_group = {
    .attrs = crc_attrs,
};

extern struct kobject *kernel_kobj;

static int __init crc32emu_init(void)
{
    int ret;

    pr_info("%s: init\n", DRIVER_NAME);

    // zarezerwuj region MMIO
    if (!request_mem_region(SYKT_GPIO_BASE, SYKT_GPIO_SIZE, DRIVER_NAME)) {
        pr_err("%s: region busy\n", DRIVER_NAME);
        return -EBUSY;
    }

    // zmapuj na wirtualny adres
    base = ioremap(SYKT_GPIO_BASE, SYKT_GPIO_SIZE);
    if (!base) {
        pr_err("%s: ioremap failed\n", DRIVER_NAME);
        release_mem_region(SYKT_GPIO_BASE, SYKT_GPIO_SIZE);
        return -ENOMEM;
    }

    // utwórz katalog w sysfs: /sys/kernel/sykt_crc32sys
    crc_kobj = kobject_create_and_add(SYSFS_DIRNAME, kernel_kobj);
    if (!crc_kobj) {
        pr_err("%s: kobject_create failed\n", DRIVER_NAME);
        iounmap(base);
        release_mem_region(SYKT_GPIO_BASE, SYKT_GPIO_SIZE);
        return -ENOMEM;
    }

    // utwórz pliki dsejmi dtejmi dcejmi drejmi
    ret = sysfs_create_group(crc_kobj, &crc_group);
    if (ret) {
        pr_err("%s: sysfs_create_group failed %d\n", DRIVER_NAME, ret);
        kobject_put(crc_kobj);
        iounmap(base);
        release_mem_region(SYKT_GPIO_BASE, SYKT_GPIO_SIZE);
        return ret;
    }

    return 0;
}

static void __exit crc32emu_exit(void)
{
    pr_info("%s: exit\n", DRIVER_NAME);

    // wysłanie komendy „shutdown” do modułu
    iowrite32(0xFFFFFFFF, base + OFF_CTRL);

    // sprzątanie
    sysfs_remove_group(crc_kobj, &crc_group);
    kobject_put(crc_kobj);
    iounmap(base);
    release_mem_region(SYKT_GPIO_BASE, SYKT_GPIO_SIZE);
}

module_init(crc32emu_init);
module_exit(crc32emu_exit);