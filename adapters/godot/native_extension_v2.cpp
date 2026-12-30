// Minimal Godot 4.4+ C-interface adapter for ec_v2_*; no godot-cpp or engine
// types inside core/.
#include "ember_core_v2.h"
#include "gdextension_interface.h"

namespace {
GDExtensionClassLibraryPtr library;
GDExtensionInterfaceGetProcAddress proc;
GDExtensionInterfaceClassdbConstructObject2 construct;
GDExtensionInterfaceObjectSetInstance set_instance;
GDExtensionInterfaceObjectMethodBindPtrcall method_ptrcall;
GDExtensionMethodBindPtr notification;
GDExtensionVariantFromTypeConstructorFunc from_int;
GDExtensionTypeFromVariantConstructorFunc to_int;
GDExtensionInterfaceVariantGetType variant_type;
GDExtensionPtrDestructor destroy_name, destroy_string;

struct alignas(8) Small {
  unsigned char bytes[8];
};
Small names[12]{}, empty_string{};

struct Instance {
  EC2_Handle *core;
} instances[8]{};

template <class T> T load(const char *name) {
  return reinterpret_cast<T>(proc(name));
}

GDExtensionObjectPtr create(void *, GDExtensionBool notify) {
  for (auto &instance : instances)
    if (!instance.core) {
      instance.core = ec_v2_create(EC2_ABI_V2, EC2_ROLE_HOST, 1);
      if (!instance.core)
        return nullptr;
      auto object = construct(&names[1]);
      if (!object) {
        ec_v2_destroy(instance.core);
        instance.core = nullptr;
        return nullptr;
      }
      set_instance(object, &names[0], &instance);
      if (notify) {
        int64_t what = 0;
        GDExtensionBool reversed = 0;
        const void *args[] = {&what, &reversed};
        method_ptrcall(notification, object, args, nullptr);
      }
      return object;
    }
  return nullptr;
}

void release(void *, GDExtensionClassInstancePtr ptr) {
  auto *instance = static_cast<Instance *>(ptr);
  ec_v2_destroy(instance->core);
  instance->core = nullptr;
}

int32_t checked_command(Instance *instance, const int64_t *values) {
  for (uint32_t i = 0; i < 3; i++)
    if (values[i] < INT32_MIN || values[i] > INT32_MAX)
      return EC2_ERR_ARGUMENT;
  return ec_v2_command(instance->core, int32_t(values[0]), int32_t(values[1]),
                       int32_t(values[2]));
}

int32_t checked_query(Instance *instance, const int64_t *values) {
  for (uint32_t i = 0; i < 3; i++)
    if (values[i] < INT32_MIN || values[i] > INT32_MAX)
      return EC2_ERR_ARGUMENT;
  return ec_v2_query(instance->core, int32_t(values[0]), int32_t(values[1]),
                     int32_t(values[2]));
}

void call_3int(Instance *instance,
               int32_t (*fn)(Instance *, const int64_t *),
               const GDExtensionConstVariantPtr *args, GDExtensionInt count,
               GDExtensionVariantPtr result, GDExtensionCallError *error) {
  int64_t output = EC2_ERR_ARGUMENT;
  if (count == 3 && instance) {
    int64_t values[3]{};
    for (uint32_t i = 0; i < 3; i++) {
      if (variant_type(args[i]) != GDEXTENSION_VARIANT_TYPE_INT) {
        error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        error->argument = i;
        error->expected = GDEXTENSION_VARIANT_TYPE_INT;
        from_int(result, &output);
        return;
      }
      to_int(&values[i], const_cast<void *>(args[i]));
    }
    output = fn(instance, values);
    error->error = GDEXTENSION_CALL_OK;
  } else {
    error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
  }
  from_int(result, &output);
}

void call_command(void *, GDExtensionClassInstancePtr ptr,
                  const GDExtensionConstVariantPtr *args, GDExtensionInt count,
                  GDExtensionVariantPtr result, GDExtensionCallError *error) {
  call_3int(static_cast<Instance *>(ptr), checked_command, args, count, result,
            error);
}

void ptrcall_command(void *, GDExtensionClassInstancePtr ptr,
                     const GDExtensionConstTypePtr *args,
                     GDExtensionTypePtr result) {
  const int64_t values[] = {*static_cast<const int64_t *>(args[0]),
                            *static_cast<const int64_t *>(args[1]),
                            *static_cast<const int64_t *>(args[2])};
  *static_cast<int64_t *>(result) =
      checked_command(static_cast<Instance *>(ptr), values);
}

void call_query(void *, GDExtensionClassInstancePtr ptr,
                const GDExtensionConstVariantPtr *args, GDExtensionInt count,
                GDExtensionVariantPtr result, GDExtensionCallError *error) {
  call_3int(static_cast<Instance *>(ptr), checked_query, args, count, result,
            error);
}

void ptrcall_query(void *, GDExtensionClassInstancePtr ptr,
                   const GDExtensionConstTypePtr *args,
                   GDExtensionTypePtr result) {
  const int64_t values[] = {*static_cast<const int64_t *>(args[0]),
                            *static_cast<const int64_t *>(args[1]),
                            *static_cast<const int64_t *>(args[2])};
  *static_cast<int64_t *>(result) =
      checked_query(static_cast<Instance *>(ptr), values);
}

void register_3int_method(int name_idx, int a0, int a1, int a2,
                          GDExtensionClassMethodCall call_fn,
                          GDExtensionClassMethodPtrCall ptrcall_fn) {
  GDExtensionPropertyInfo returns{};
  returns.type = GDEXTENSION_VARIANT_TYPE_INT;
  returns.name = &names[6];
  returns.class_name = &names[6];
  returns.hint_string = &empty_string;
  returns.usage = 6;
  GDExtensionPropertyInfo arguments[3] = {returns, returns, returns};
  arguments[0].name = &names[a0];
  arguments[1].name = &names[a1];
  arguments[2].name = &names[a2];
  GDExtensionClassMethodArgumentMetadata metadata[3] = {
      GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
      GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64,
      GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64};
  GDExtensionClassMethodInfo method{};
  method.name = &names[name_idx];
  method.call_func = call_fn;
  method.ptrcall_func = ptrcall_fn;
  method.method_flags = 1;
  method.has_return_value = 1;
  method.return_value_info = &returns;
  method.return_value_metadata =
      GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
  method.argument_count = 3;
  method.arguments_info = arguments;
  method.arguments_metadata = metadata;
  load<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(
      "classdb_register_extension_class_method")(library, &names[0], &method);
}

void initialize(void *, GDExtensionInitializationLevel level) {
  if (level != GDEXTENSION_INITIALIZATION_SCENE)
    return;
  auto new_name = load<GDExtensionInterfaceStringNameNewWithUtf8Chars>(
      "string_name_new_with_utf8_chars");
  const char *labels[] = {"EmberCoreV2Native", "RefCounted", "command",
                          "operation",         "a",          "b",
                          "",                  "Object",     "notification",
                          "query",             "kind",       "index"};
  for (uint32_t i = 0; i < 12; i++)
    new_name(&names[i], labels[i]);
  load<GDExtensionInterfaceStringNewWithUtf8Chars>(
      "string_new_with_utf8_chars")(&empty_string, "");
  notification = load<GDExtensionInterfaceClassdbGetMethodBind>(
      "classdb_get_method_bind")(&names[7], &names[8], 4023243586);
  GDExtensionClassCreationInfo4 info{};
  info.is_exposed = 1;
  info.create_instance_func = create;
  info.free_instance_func = release;
  load<GDExtensionInterfaceClassdbRegisterExtensionClass4>(
      "classdb_register_extension_class4")(library, &names[0], &names[1],
                                           &info);
  register_3int_method(2, 3, 4, 5, call_command, ptrcall_command);
  register_3int_method(9, 10, 11, 5, call_query, ptrcall_query);
}

void deinitialize(void *, GDExtensionInitializationLevel level) {
  if (level != GDEXTENSION_INITIALIZATION_SCENE)
    return;
  load<GDExtensionInterfaceClassdbUnregisterExtensionClass>(
      "classdb_unregister_extension_class")(library, &names[0]);
  for (auto &name : names)
    destroy_name(&name);
  destroy_string(&empty_string);
}
} // namespace

extern "C" EC2_API GDExtensionBool ember_core_v2_extension_init(
    GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr lib,
    GDExtensionInitialization *init) {
  proc = get_proc;
  library = lib;
  construct = load<GDExtensionInterfaceClassdbConstructObject2>(
      "classdb_construct_object2");
  set_instance =
      load<GDExtensionInterfaceObjectSetInstance>("object_set_instance");
  method_ptrcall = load<GDExtensionInterfaceObjectMethodBindPtrcall>(
      "object_method_bind_ptrcall");
  variant_type = load<GDExtensionInterfaceVariantGetType>("variant_get_type");
  from_int = load<GDExtensionInterfaceGetVariantFromTypeConstructor>(
      "get_variant_from_type_constructor")(GDEXTENSION_VARIANT_TYPE_INT);
  to_int = load<GDExtensionInterfaceGetVariantToTypeConstructor>(
      "get_variant_to_type_constructor")(GDEXTENSION_VARIANT_TYPE_INT);
  auto destructor = load<GDExtensionInterfaceVariantGetPtrDestructor>(
      "variant_get_ptr_destructor");
  destroy_name = destructor(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
  destroy_string = destructor(GDEXTENSION_VARIANT_TYPE_STRING);
  init->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
  init->initialize = initialize;
  init->deinitialize = deinitialize;
  init->userdata = nullptr;
  return 1;
}
