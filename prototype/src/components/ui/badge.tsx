import * as React from "react";
import { cva, type VariantProps } from "class-variance-authority";
import { cn } from "@/lib/utils";

const badgeVariants = cva(
  "inline-flex items-center rounded border px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider transition-colors",
  {
    variants: {
      variant: {
        default: "border-sky-500/40 bg-sky-500/15 text-sky-300",
        secondary: "border-border bg-secondary text-secondary-foreground",
        destructive: "border-red-500/40 bg-red-500/15 text-red-300",
        emerald: "border-emerald-500/40 bg-emerald-500/15 text-emerald-300",
        amber: "border-amber-500/40 bg-amber-500/15 text-amber-300",
        outline: "border-border text-muted-foreground",
      },
    },
    defaultVariants: {
      variant: "default",
    },
  }
);

export interface BadgeProps
  extends React.HTMLAttributes<HTMLDivElement>,
    VariantProps<typeof badgeVariants> {}

function Badge({ className, variant, ...props }: BadgeProps) {
  return <div className={cn(badgeVariants({ variant }), className)} {...props} />;
}

export { Badge, badgeVariants };
