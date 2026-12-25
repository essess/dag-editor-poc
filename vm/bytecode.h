#ifndef DGB_BYTECODE_H
#define DGB_BYTECODE_H

#include <stdint.h>

#define DGB_MAGIC   0x44474231u /* "DGB1" */
#define DGB_VERSION 2u

typedef enum {
    DGB_OP_END = 0,
    DGB_OP_CONST,        /* dst=slot, a=const_idx */
    DGB_OP_LOAD_INPUT,   /* dst=slot, a=input_idx */
    DGB_OP_STORE_OUTPUT, /* a=slot, b=output_idx */
    DGB_OP_ADD,          /* dst, a, b */
    DGB_OP_SUB,          /* dst, a, b */
    DGB_OP_MUL,          /* dst, a, b */
    DGB_OP_DIV,          /* dst, a, b */
    DGB_OP_MOD,          /* dst, a, b (integer mod) */
    DGB_OP_NEG,          /* dst, a */
    DGB_OP_ABS,          /* dst, a */
    DGB_OP_MIN,          /* dst, a, b */
    DGB_OP_MAX,          /* dst, a, b */
    DGB_OP_CLAMP,        /* dst, a=in, b=lo, c=hi */
    DGB_OP_SCALE,        /* dst, a=in, b=factor_const, c=offset_const */
    DGB_OP_CMP_EQ,       /* dst, a, b */
    DGB_OP_CMP_NE,
    DGB_OP_CMP_LT,
    DGB_OP_CMP_LE,
    DGB_OP_CMP_GT,
    DGB_OP_CMP_GE,
    DGB_OP_AND,          /* dst, a, b */
    DGB_OP_OR,
    DGB_OP_XOR,
    DGB_OP_NOT,          /* dst, a */
    DGB_OP_MUX,          /* dst, a=cond, b=a_val, c=b_val */
    /* stateful: a=state_idx, b/c/d=slots/consts as noted */
    DGB_OP_HYST,         /* dst, a=state_idx, b=in_slot, c=upper_const, d=lower_const (flags: bit0=polarity) */
    DGB_OP_EDGE_RISE,    /* dst, a=state_idx, b=in_slot */
    DGB_OP_EDGE_FALL,    /* dst, a=state_idx, b=in_slot */
    DGB_OP_DELAY_ON,     /* dst, a=state_idx, b=in_slot, c=time_const */
    DGB_OP_DELAY_OFF,    /* dst, a=state_idx, b=in_slot, c=time_const */
    DGB_OP_SR_LATCH,     /* dst, a=state_idx, b=set_slot, c=reset_slot */
    DGB_OP_TOGGLE,       /* dst, a=state_idx, b=trig_slot, c=set_slot, d=reset_slot */
    DGB_OP_PULSE,        /* dst, a=state_idx, b=trig_slot, c=params_const (count,time_on,time_off,flags packed index) */
    DGB_OP_FLASH,        /* dst, a=state_idx, b=enable_slot, c=params_const */
    DGB_OP_CHANGED,      /* dst, a=state_idx, b=in_slot, c=params_const */
    DGB_OP_TABLE1D,      /* dst, a=in_slot, b=table_idx */
    DGB_OP_TABLE2D,      /* dst, a=x_slot, b=y_slot, c=table_idx */
    DGB_OP_COUNT
} dgb_op_t;

typedef struct {
    uint16_t op;
    uint16_t dst;
    uint16_t a;
    uint16_t b;
    uint16_t c;   /* extra operand */
    uint16_t flags;
} dgb_instr_t; /* 12 bytes */

typedef struct {
    uint32_t magic;
    uint32_t version;
    uint16_t instr_count;
    uint16_t slot_count;
    uint16_t state_words;
    uint16_t const_count;
    uint16_t input_count;
    uint16_t output_count;
    uint16_t table_count;
    uint16_t reserved;
} dgb_header_t;

/* Table descriptor in blob */
typedef struct {
    uint16_t kind;      /* 1=1D, 2=2D */
    uint16_t x_count;
    uint16_t y_count;   /* 1 for 1D */
    uint16_t z_offset;  /* index into table data floats (relative to table data start) */
    uint16_t x_offset;
    uint16_t y_offset;
} dgb_table_desc_t;

#endif /* DGB_BYTECODE_H */
