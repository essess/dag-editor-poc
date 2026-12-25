#ifndef DGB_VM_H
#define DGB_VM_H

#include <stdint.h>
#include <stdbool.h>
#include "bytecode.h"

typedef union { float f; int32_t i; uint32_t u; } dgb_value_t;

typedef struct dgb_program {
    const dgb_header_t *header;
    const dgb_instr_t  *instrs;
    const dgb_value_t  *consts;
    const uint16_t     *input_slots;   /* input_count entries: slot index */
    const uint16_t     *output_slots;  /* output_count entries: slot index */
    const uint32_t     *state_init;    /* state_words entries */
    const dgb_table_desc_t *tables;
    const float        *table_data;
    uint32_t table_data_count;
} dgb_program_t;

typedef struct {
    const dgb_program_t *program;
    dgb_value_t *slots;
    uint32_t    *state;
} dgb_vm_t;

bool dgb_program_load(const void *blob, uint32_t size, dgb_program_t *out);
uint32_t dgb_program_slot_count(const dgb_program_t *p);
uint32_t dgb_program_state_words(const dgb_program_t *p);
uint32_t dgb_program_input_count(const dgb_program_t *p);
uint32_t dgb_program_output_count(const dgb_program_t *p);

void dgb_vm_init(dgb_vm_t *vm, const dgb_program_t *program, dgb_value_t *slots, uint32_t *state);
void dgb_vm_set_input(dgb_vm_t *vm, uint32_t input_index, dgb_value_t v);
void dgb_vm_set_input_f(dgb_vm_t *vm, uint32_t input_index, float v);
dgb_value_t dgb_vm_get_output(const dgb_vm_t *vm, uint32_t output_index);
float dgb_vm_get_output_f(const dgb_vm_t *vm, uint32_t output_index);
void dgb_vm_eval(dgb_vm_t *vm, float dt_ms); /* one eval, runs to completion */

uint32_t dgb_ping(void);

#endif /* DGB_VM_H */
