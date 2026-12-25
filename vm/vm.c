#include "vm.h"
#include <stddef.h>

uint32_t dgb_ping(void) { return 42; }

static uint32_t align4_u32(uint32_t n) { return (n + 3u) & ~3u; }

bool dgb_program_load(const void *blob, uint32_t size, dgb_program_t *out) {
    if (!blob || !out || size < sizeof(dgb_header_t)) return false;
    const uint8_t *p = (const uint8_t*)blob;
    const dgb_header_t *h = (const dgb_header_t*)p;
    if (h->magic != DGB_MAGIC || h->version != DGB_VERSION) return false;

    uint32_t off = (uint32_t)sizeof(dgb_header_t);

    uint32_t instr_bytes = (uint32_t)h->instr_count * (uint32_t)sizeof(dgb_instr_t);
    if (size < off + instr_bytes) return false;
    out->instrs = (const dgb_instr_t*)(p + off);
    off = align4_u32(off + instr_bytes);

    uint32_t const_bytes = (uint32_t)h->const_count * (uint32_t)sizeof(dgb_value_t);
    if (size < off + const_bytes) return false;
    out->consts = (const dgb_value_t*)(p + off);
    off += const_bytes;

    uint32_t in_bytes = (uint32_t)h->input_count * (uint32_t)sizeof(uint16_t);
    if (size < off + in_bytes) return false;
    out->input_slots = (const uint16_t*)(p + off);
    off = align4_u32(off + in_bytes);

    uint32_t out_bytes = (uint32_t)h->output_count * (uint32_t)sizeof(uint16_t);
    if (size < off + out_bytes) return false;
    out->output_slots = (const uint16_t*)(p + off);
    off = align4_u32(off + out_bytes);

    uint32_t st_bytes = (uint32_t)h->state_words * (uint32_t)sizeof(uint32_t);
    if (size < off + st_bytes) return false;
    out->state_init = (const uint32_t*)(p + off);
    off += st_bytes;

    uint32_t td_bytes = (uint32_t)h->table_count * (uint32_t)sizeof(dgb_table_desc_t);
    if (size < off + td_bytes) return false;
    out->tables = (const dgb_table_desc_t*)(p + off);
    off += td_bytes;

    if (size < off) return false;
    out->table_data = (const float*)(p + off);
    out->table_data_count = (size - off) / (uint32_t)sizeof(float);
    out->header = h;
    return true;
}

uint32_t dgb_program_slot_count(const dgb_program_t *p) { return p && p->header ? p->header->slot_count : 0; }
uint32_t dgb_program_state_words(const dgb_program_t *p) { return p && p->header ? p->header->state_words : 0; }
uint32_t dgb_program_input_count(const dgb_program_t *p) { return p && p->header ? p->header->input_count : 0; }
uint32_t dgb_program_output_count(const dgb_program_t *p) { return p && p->header ? p->header->output_count : 0; }

void dgb_vm_init(dgb_vm_t *vm, const dgb_program_t *program, dgb_value_t *slots, uint32_t *state) {
    if (!vm) return;
    vm->program = program;
    vm->slots = slots;
    vm->state = state;
    if (program && program->header && slots) {
        for (uint32_t i = 0; i < program->header->slot_count; i++) slots[i].u = 0;
    }
    if (program && program->header && state) {
        for (uint32_t i = 0; i < program->header->state_words; i++) {
            state[i] = program->state_init ? program->state_init[i] : 0;
        }
    }
}

void dgb_vm_set_input(dgb_vm_t *vm, uint32_t input_index, dgb_value_t v) {
    if (!vm || !vm->program || !vm->program->header || !vm->slots) return;
    if (input_index >= vm->program->header->input_count) return;
    uint16_t slot = vm->program->input_slots[input_index];
    if (slot >= vm->program->header->slot_count) return;
    vm->slots[slot] = v;
}

void dgb_vm_set_input_f(dgb_vm_t *vm, uint32_t input_index, float v) {
    dgb_value_t dv; dv.f = v;
    dgb_vm_set_input(vm, input_index, dv);
}

dgb_value_t dgb_vm_get_output(const dgb_vm_t *vm, uint32_t output_index) {
    dgb_value_t z; z.u = 0;
    if (!vm || !vm->program || !vm->program->header || !vm->slots) return z;
    if (output_index >= vm->program->header->output_count) return z;
    uint16_t slot = vm->program->output_slots[output_index];
    if (slot >= vm->program->header->slot_count) return z;
    return vm->slots[slot];
}

float dgb_vm_get_output_f(const dgb_vm_t *vm, uint32_t output_index) {
    return dgb_vm_get_output(vm, output_index).f;
}

static float slot_f(const dgb_vm_t *vm, uint16_t s) {
    if (!vm || !vm->slots || !vm->program || !vm->program->header) return 0.0f;
    if (s >= vm->program->header->slot_count) return 0.0f;
    return vm->slots[s].f;
}
static void set_f(dgb_vm_t *vm, uint16_t s, float v) {
    if (!vm || !vm->slots || !vm->program || !vm->program->header) return;
    if (s >= vm->program->header->slot_count) return;
    vm->slots[s].f = v;
}
static float const_f(const dgb_vm_t *vm, uint16_t idx) {
    if (!vm || !vm->program || !vm->program->consts || !vm->program->header) return 0.0f;
    if (idx >= vm->program->header->const_count) return 0.0f;
    return vm->program->consts[idx].f;
}
static uint32_t *state_u(dgb_vm_t *vm, uint16_t idx) {
    if (!vm || !vm->state || !vm->program || !vm->program->header) return NULL;
    if (idx >= vm->program->header->state_words) return NULL;
    return &vm->state[idx];
}
static float state_f(dgb_vm_t *vm, uint16_t idx) {
    uint32_t *p = state_u(vm, idx);
    if (!p) return 0.0f;
    union { uint32_t u; float f; } v; v.u = *p; return v.f;
}
static void set_state_f(dgb_vm_t *vm, uint16_t idx, float val) {
    uint32_t *p = state_u(vm, idx);
    if (!p) return;
    union { uint32_t u; float f; } v; v.f = val; *p = v.u;
}

static float table1d_lookup(const float *xs, const float *ys, uint16_t n, float x) {
    if (n == 0) return 0.0f;
    if (x <= xs[0]) return ys[0];
    if (x >= xs[n-1]) return ys[n-1];
    for (uint16_t i = 0; i + 1 < n; i++) {
        float x0 = xs[i], x1 = xs[i+1];
        if (x >= x0 && x <= x1) {
            float t = (x - x0) / ((x1 - x0) + 0.0000001f);
            return ys[i] + t * (ys[i+1] - ys[i]);
        }
    }
    return ys[n-1];
}

void dgb_vm_eval(dgb_vm_t *vm, float dt_ms) {
    if (!vm || !vm->program || !vm->program->header) return;
    const dgb_program_t *p = vm->program;
    for (uint16_t i = 0; i < p->header->instr_count; i++) {
        const dgb_instr_t *ins = &p->instrs[i];
        switch (ins->op) {
        case DGB_OP_END: return;
        case DGB_OP_CONST: set_f(vm, ins->dst, const_f(vm, ins->a)); break;
        case DGB_OP_LOAD_INPUT: set_f(vm, ins->dst, slot_f(vm, ins->a)); break;
        case DGB_OP_STORE_OUTPUT: set_f(vm, ins->b, slot_f(vm, ins->a)); break;
        case DGB_OP_ADD: set_f(vm, ins->dst, slot_f(vm, ins->a) + slot_f(vm, ins->b)); break;
        case DGB_OP_SUB: set_f(vm, ins->dst, slot_f(vm, ins->a) - slot_f(vm, ins->b)); break;
        case DGB_OP_MUL: set_f(vm, ins->dst, slot_f(vm, ins->a) * slot_f(vm, ins->b)); break;
        case DGB_OP_DIV: { float d = slot_f(vm, ins->b); set_f(vm, ins->dst, d != 0.0f ? slot_f(vm, ins->a) / d : 0.0f); } break;
        case DGB_OP_MOD: { float d = slot_f(vm, ins->b); set_f(vm, ins->dst, d != 0.0f ? (float)((int32_t)slot_f(vm, ins->a) % (int32_t)d) : 0.0f); } break;
        case DGB_OP_NEG: set_f(vm, ins->dst, -slot_f(vm, ins->a)); break;
        case DGB_OP_ABS: { float v = slot_f(vm, ins->a); set_f(vm, ins->dst, v < 0.0f ? -v : v); } break;
        case DGB_OP_MIN: { float a=slot_f(vm,ins->a), b=slot_f(vm,ins->b); set_f(vm,ins->dst,a<b?a:b);} break;
        case DGB_OP_MAX: { float a=slot_f(vm,ins->a), b=slot_f(vm,ins->b); set_f(vm,ins->dst,a>b?a:b);} break;
        case DGB_OP_CLAMP: { float x=slot_f(vm,ins->a), lo=slot_f(vm,ins->b), hi=slot_f(vm,ins->c); if(x<lo)x=lo; if(x>hi)x=hi; set_f(vm,ins->dst,x);} break;
        case DGB_OP_SCALE: set_f(vm, ins->dst, slot_f(vm,ins->a) * const_f(vm,ins->b) + const_f(vm,ins->c)); break;
        case DGB_OP_CMP_EQ: set_f(vm,ins->dst, slot_f(vm,ins->a) == slot_f(vm,ins->b) ? 1.0f:0.0f); break;
        case DGB_OP_CMP_NE: set_f(vm,ins->dst, slot_f(vm,ins->a) != slot_f(vm,ins->b) ? 1.0f:0.0f); break;
        case DGB_OP_CMP_LT: set_f(vm,ins->dst, slot_f(vm,ins->a) <  slot_f(vm,ins->b) ? 1.0f:0.0f); break;
        case DGB_OP_CMP_LE: set_f(vm,ins->dst, slot_f(vm,ins->a) <= slot_f(vm,ins->b) ? 1.0f:0.0f); break;
        case DGB_OP_CMP_GT: set_f(vm,ins->dst, slot_f(vm,ins->a) >  slot_f(vm,ins->b) ? 1.0f:0.0f); break;
        case DGB_OP_CMP_GE: set_f(vm,ins->dst, slot_f(vm,ins->a) >= slot_f(vm,ins->b) ? 1.0f:0.0f); break;
        case DGB_OP_AND: set_f(vm,ins->dst,(slot_f(vm,ins->a)!=0.0f && slot_f(vm,ins->b)!=0.0f)?1.0f:0.0f); break;
        case DGB_OP_OR:  set_f(vm,ins->dst,(slot_f(vm,ins->a)!=0.0f || slot_f(vm,ins->b)!=0.0f)?1.0f:0.0f); break;
        case DGB_OP_XOR: set_f(vm,ins->dst,((slot_f(vm,ins->a)!=0.0f) != (slot_f(vm,ins->b)!=0.0f))?1.0f:0.0f); break;
        case DGB_OP_NOT: set_f(vm,ins->dst,(slot_f(vm,ins->a)==0.0f)?1.0f:0.0f); break;
        case DGB_OP_MUX: set_f(vm,ins->dst, (slot_f(vm,ins->a)!=0.0f) ? slot_f(vm,ins->c) : slot_f(vm,ins->b)); break;

        case DGB_OP_HYST: {
            /* state: [out_bool_as_u32] */
            uint32_t *st = state_u(vm, ins->a);
            if (!st) { set_f(vm,ins->dst,0); break; }
            float x = slot_f(vm,ins->b);
            float upper = const_f(vm,ins->c);
            float lower = const_f(vm,ins->flags & 0x7FFF);
            bool polarity = (ins->flags & 0x8000) != 0;
            uint32_t out = *st;
            if (polarity) { if (x >= upper) out = 1; else if (x <= lower) out = 0; }
            else { if (x <= lower) out = 1; else if (x >= upper) out = 0; }
            *st = out;
            set_f(vm,ins->dst, out ? 1.0f : 0.0f);
        } break;

        case DGB_OP_EDGE_RISE:
        case DGB_OP_EDGE_FALL: {
            uint32_t *st = state_u(vm, ins->a);
            if (!st) { set_f(vm,ins->dst,0); break; }
            bool inp = slot_f(vm,ins->b) != 0.0f;
            bool prev = (*st != 0);
            *st = inp ? 1u : 0u;
            bool out = (ins->op == DGB_OP_EDGE_RISE) ? (inp && !prev) : (!inp && prev);
            set_f(vm,ins->dst,out ? 1.0f:0.0f);
        } break;

        case DGB_OP_DELAY_ON:
        case DGB_OP_DELAY_OFF: {
            /* state layout: [out_bool, accum_bits] */
            uint32_t *st = state_u(vm, ins->a);
            if (!st) { set_f(vm,ins->dst,0); break; }
            uint32_t *acc = state_u(vm, (uint16_t)(ins->a + 1));
            bool inp = slot_f(vm,ins->b) != 0.0f;
            float tms = const_f(vm,ins->c);
            float accum = acc ? state_f(vm, (uint16_t)(ins->a+1)) : 0.0f;
            bool out = (*st != 0);
            if (ins->op == DGB_OP_DELAY_ON) {
                if (inp) { accum += dt_ms; if (accum >= tms) out = true; }
                else { accum = 0.0f; out = false; }
            } else {
                if (inp) { out = true; accum = 0.0f; }
                else if (out) { accum += dt_ms; if (accum >= tms) { out = false; accum = 0.0f; } }
            }
            *st = out ? 1u : 0u;
            if (acc) set_state_f(vm, (uint16_t)(ins->a+1), accum);
            set_f(vm,ins->dst,out?1.0f:0.0f);
        } break;

        case DGB_OP_SR_LATCH: {
            uint32_t *st = state_u(vm, ins->a);
            if (!st) { set_f(vm,ins->dst,0); break; }
            bool setv = slot_f(vm,ins->b) != 0.0f;
            bool rst  = slot_f(vm,ins->c) != 0.0f;
            if (setv) *st = 1u;
            if (rst)  *st = 0u;
            if (setv && rst) *st = 0u;
            set_f(vm,ins->dst, (*st)?1.0f:0.0f);
        } break;

        case DGB_OP_TOGGLE: {
            /* state: [out_bool, prev_trig_bool] */
            uint32_t *st = state_u(vm, ins->a);
            uint32_t *prev = state_u(vm, (uint16_t)(ins->a+1));
            if (!st) { set_f(vm,ins->dst,0); break; }
            bool trig = slot_f(vm,ins->b) != 0.0f;
            bool setv = slot_f(vm,ins->c) != 0.0f;
            bool rst  = slot_f(vm,ins->flags) != 0.0f;
            bool prev_trig = prev ? (*prev != 0) : false;
            if (trig && !prev_trig) *st = (*st ? 0u : 1u);
            if (setv) *st = 1u;
            if (rst)  *st = 0u;
            if (prev) *prev = trig ? 1u : 0u;
            set_f(vm,ins->dst, (*st)?1.0f:0.0f);
        } break;

        case DGB_OP_CHANGED: {
            /* state: [has_prev(u32), prev(f32 bits), out(u32), accum(f32 bits)] */
            uint32_t *has = state_u(vm, ins->a);
            if (!has) { set_f(vm,ins->dst,0); break; }
            float x = slot_f(vm,ins->b);
            float threshold = const_f(vm,ins->c);
            float time_on = const_f(vm,ins->flags);
            float prev = state_f(vm, (uint16_t)(ins->a+1));
            uint32_t out = *state_u(vm, (uint16_t)(ins->a+2));
            float accum = state_f(vm, (uint16_t)(ins->a+3));
            if (*has) {
                float delta = x - prev; if (delta < 0) delta = -delta;
                if (delta >= threshold) { accum = time_on; out = 1; }
            } else {
                *has = 1u;
            }
            set_state_f(vm, (uint16_t)(ins->a+1), x);
            if (out) { accum -= dt_ms; if (accum <= 0.0f) { accum = 0.0f; out = 0; } }
            *state_u(vm, (uint16_t)(ins->a+2)) = out;
            set_state_f(vm, (uint16_t)(ins->a+3), accum);
            set_f(vm,ins->dst,out?1.0f:0.0f);
        } break;

        case DGB_OP_TABLE1D: {
            uint16_t tidx = ins->b;
            if (tidx >= p->header->table_count) { set_f(vm,ins->dst,0); break; }
            const dgb_table_desc_t *t = &p->tables[tidx];
            if (t->x_count == 0) { set_f(vm,ins->dst,0); break; }
            const float *xs = p->table_data + t->x_offset;
            const float *ys = p->table_data + t->z_offset; /* y values stored in z_offset for 1D */
            float x = slot_f(vm,ins->a);
            set_f(vm,ins->dst, table1d_lookup(xs, ys, t->x_count, x));
        } break;

        case DGB_OP_TABLE2D: {
            uint16_t tidx = ins->c;
            if (tidx >= p->header->table_count) { set_f(vm,ins->dst,0); break; }
            const dgb_table_desc_t *t = &p->tables[tidx];
            uint16_t nx = t->x_count, ny = t->y_count;
            if (nx == 0 || ny == 0) { set_f(vm,ins->dst,0); break; }
            const float *xs = p->table_data + t->x_offset;
            const float *ys = p->table_data + t->y_offset;
            const float *zs = p->table_data + t->z_offset;
            float x = slot_f(vm,ins->a);
            float y = slot_f(vm,ins->b);
            /* bilinear */
            uint16_t xi0=0, xi1=0, yi0=0, yi1=0; float tx=0, ty=0;
            if (x <= xs[0]) { xi0=xi1=0; tx=0; } else if (x >= xs[nx-1]) { xi0=xi1=nx-1; tx=0; }
            else { for (uint16_t k=0;k+1<nx;k++){ if(x>=xs[k]&&x<=xs[k+1]){xi0=k;xi1=k+1;tx=(x-xs[k])/((xs[k+1]-xs[k])+0.0000001f);break;} } }
            if (y <= ys[0]) { yi0=yi1=0; ty=0; } else if (y >= ys[ny-1]) { yi0=yi1=ny-1; ty=0; }
            else { for (uint16_t k=0;k+1<ny;k++){ if(y>=ys[k]&&y<=ys[k+1]){yi0=k;yi1=k+1;ty=(y-ys[k])/((ys[k+1]-ys[k])+0.0000001f);break;} } }
            float z00 = zs[yi0*nx + xi0];
            float z10 = zs[yi0*nx + xi1];
            float z01 = zs[yi1*nx + xi0];
            float z11 = zs[yi1*nx + xi1];
            float z0 = z00 + tx*(z10-z00);
            float z1 = z01 + tx*(z11-z01);
            set_f(vm,ins->dst, z0 + ty*(z1-z0));
        } break;

        case DGB_OP_PULSE: {
            /* state: [prev_trig, remaining, phase_on, accum] */
            uint32_t *st_prev = state_u(vm, ins->a);
            if (!st_prev) { set_f(vm,ins->dst,0); break; }
            uint32_t *st_rem  = state_u(vm, (uint16_t)(ins->a+1));
            uint32_t *st_on   = state_u(vm, (uint16_t)(ins->a+2));
            uint32_t *st_acc  = state_u(vm, (uint16_t)(ins->a+3));
            bool trig = slot_f(vm,ins->b) != 0.0f;
            float count_f = const_f(vm, ins->c);
            float time_on = const_f(vm, (uint16_t)(ins->c+1));
            float time_off = const_f(vm, (uint16_t)(ins->c+2));
            uint32_t flagsv = (uint32_t)const_f(vm, (uint16_t)(ins->c+3));
            bool retrigger = (flagsv & 1u) != 0;
            bool rising = (flagsv & 2u) != 0;
            bool prev_trig = (*st_prev != 0);
            *st_prev = trig ? 1u : 0u;
            bool edge = rising ? (trig && !prev_trig) : (!trig && prev_trig);
            float remaining = st_rem ? state_f(vm,(uint16_t)(ins->a+1)) : 0.0f;
            bool phase_on = st_on ? (*st_on != 0) : false;
            float accum = st_acc ? state_f(vm,(uint16_t)(ins->a+3)) : 0.0f;
            if (edge) {
                if (retrigger || remaining <= 0.0f) {
                    remaining = count_f; accum = 0.0f; phase_on = true;
                }
            }
            if (remaining > 0.0f) {
                accum += dt_ms;
                if (phase_on) {
                    if (accum >= time_on) { phase_on = false; accum = 0.0f; remaining -= 1.0f; if (remaining <= 0.0f) { remaining = 0.0f; accum = 0.0f; } }
                } else {
                    if (accum >= time_off) { phase_on = true; accum = 0.0f; }
                }
            } else { phase_on = false; accum = 0.0f; }
            if (st_rem) set_state_f(vm,(uint16_t)(ins->a+1), remaining);
            if (st_on) *st_on = phase_on ? 1u : 0u;
            if (st_acc) set_state_f(vm,(uint16_t)(ins->a+3), accum);
            set_f(vm,ins->dst, phase_on ? 1.0f : 0.0f);
        } break;

        case DGB_OP_FLASH: {
            uint32_t *st_on = state_u(vm, ins->a);
            if (!st_on) { set_f(vm,ins->dst,0); break; }
            uint32_t *st_acc = state_u(vm, (uint16_t)(ins->a+1));
            bool enable = slot_f(vm,ins->b) != 0.0f;
            float time_on = const_f(vm, ins->c);
            float time_off = const_f(vm, (uint16_t)(ins->c+1));
            bool on = (*st_on != 0);
            float accum = st_acc ? state_f(vm,(uint16_t)(ins->a+1)) : 0.0f;
            if (!enable) { on = false; accum = 0.0f; }
            else {
                if (!on && accum == 0.0f) { on = true; }
                accum += dt_ms;
                if (on) { if (accum >= time_on) { on = false; accum = 0.0f; } }
                else { if (accum >= time_off) { on = true; accum = 0.0f; } }
            }
            *st_on = on ? 1u : 0u;
            if (st_acc) set_state_f(vm,(uint16_t)(ins->a+1), accum);
            set_f(vm,ins->dst, on ? 1.0f : 0.0f);
        } break;

        default:
            break;
        }
    }
}
