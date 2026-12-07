// Replication stub: upstream PL-VIWO references OptionsZupt / ZuptUpdater (zero-velocity update) but never released
// them (author in issue #2: "I did not release the zupt code"). This stub keeps ZUPT disabled.
#ifndef VIW_OPTIONSZUPT_STUB_H
#define VIW_OPTIONSZUPT_STUB_H
#include <cstdio>
#include <memory>
namespace ov_core { class YamlParser; }
namespace viw {
struct OptionsZupt {
  bool enabled = false;
  void load(const std::shared_ptr<ov_core::YamlParser> &parser = nullptr) { (void)parser; }
  void print() { std::printf("\t- zupt: disabled (replication stub, code not released upstream)\n"); }
};
} // namespace viw
#endif
